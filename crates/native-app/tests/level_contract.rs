use serde_json::{json, Value};
use std::{collections::HashMap, sync::{Arc, Mutex}, time::Duration};
use wealthfolio_core::secrets::SecretStore;
use wealthfolio_native::{Command, Engine, Reply};

#[derive(Default)]
struct TestSecrets(Mutex<HashMap<String, String>>);
impl SecretStore for TestSecrets {
    fn get_secret(&self, key: &str) -> wealthfolio_core::Result<Option<String>> { Ok(self.0.lock().unwrap().get(key).cloned()) }
    fn set_secret(&self, key: &str, value: &str) -> wealthfolio_core::Result<()> { self.0.lock().unwrap().insert(key.into(), value.into()); Ok(()) }
    fn delete_secret(&self, key: &str) -> wealthfolio_core::Result<()> { self.0.lock().unwrap().remove(key); Ok(()) }
}
async fn request(engine: &Engine, method: &str, path: &str, body: Value) -> Reply {
    engine.request(Command { method: method.into(), path: path.into(), body }).await.unwrap()
}
fn sql(dir: &std::path::Path, statement: &str) -> String {
    let db = walk(dir).into_iter().find(|p| p.is_file() && p.extension().map(|e| e == "db").unwrap_or(false)).expect("db");
    let out = std::process::Command::new("sqlite3").arg(db).arg(statement).output().unwrap();
    String::from_utf8_lossy(&out.stdout).to_string() + &String::from_utf8_lossy(&out.stderr)
}
fn walk(dir: &std::path::Path) -> Vec<std::path::PathBuf> {
    let mut out = vec![];
    for e in std::fs::read_dir(dir).unwrap().flatten() { let p = e.path(); if p.is_dir() { out.extend(walk(&p)); } out.push(p); }
    out
}

#[tokio::test(flavor = "multi_thread")]
async fn accounts_valued_to_different_days_are_levelled_by_an_update() {
    let directory = tempfile::tempdir().unwrap();
    let engine = Engine::open(directory.path().to_str().unwrap(), Arc::new(TestSecrets::default())).await.unwrap();
    let _ = request(&engine, "PUT", "/api/v1/settings", json!({"baseCurrency":"USD","timezone":"UTC","onboardingCompleted":true})).await;
    let mut ids = vec![];
    for name in ["A", "B"] {
        let account = request(&engine, "POST", "/api/v1/accounts", json!({"name":name,"accountType":"CASH","currency":"USD","isDefault":name=="A","isActive":true,"trackingMode":"TRANSACTIONS"})).await;
        let id = account.body["id"].as_str().unwrap().to_string();
        let made = request(&engine, "POST", "/api/v1/activities", json!({"accountId":id,"activityType":"DEPOSIT","activityDate":"2026-09-10T12:00:00Z","currency":"USD","amount":"100","sourceSystem":"MANUAL"})).await;
        assert_eq!(made.status, 200, "{}", made.body);
        ids.push(id);
    }
    for _ in 0..40 {
        tokio::time::sleep(Duration::from_millis(500)).await;
        let rows = sql(directory.path(), "select count(distinct account_id) from daily_account_valuation;");
        if rows.trim() == "2" { break; }
    }
    // Leave account B a day behind, as happens when only account A receives an entry on a new day.
    let _ = (sql(directory.path(), &format!("delete from daily_account_valuation where account_id='{}' and valuation_date=(select max(valuation_date) from daily_account_valuation);", ids[1])));
    assert_eq!(sql(directory.path(), "select count(distinct last) from (select max(valuation_date) as last from daily_account_valuation group by account_id);").trim(), "2");
    // The native client has no body to send. An absent body is rejected, so it sends an empty object.
    let bare = request(&engine, "POST", "/api/v1/portfolio/update", Value::Null).await;
    assert_eq!(bare.status, 400, "an absent body is expected to be rejected: {}", bare.body);
    let update = request(&engine, "POST", "/api/v1/portfolio/update", json!({})).await;
    assert_eq!(update.status, 202, "{}", update.body);
    let mut healed = false;
    for _ in 0..60 {
        tokio::time::sleep(Duration::from_millis(500)).await;
        let lasts = sql(directory.path(), "select count(distinct last) from (select max(valuation_date) as last from daily_account_valuation group by account_id);");
        if lasts.trim() == "1" { healed = true; break; }
    }
    println!("after update:\n{}", sql(directory.path(), "select account_id, max(valuation_date), count(*) from daily_account_valuation group by 1;"));
    assert!(healed, "the update did not bring every account to the same day");
}
