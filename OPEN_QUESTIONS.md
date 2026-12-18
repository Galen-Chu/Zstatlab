# SPDX-License-Identifier: MIT
# OPEN_QUESTIONS.md — 規格未定義／矛盾之處，依 AGENTS.md 工作流程記錄，由使用者決定後回寫 SA。

| 日期 | 相關章節 | 問題 | 建議選項 |
| --- | --- | --- | --- |
| 2026-12-18 | SA §9 隱私、module_contracts 2.3 | `data.sensitive` 的處理寫「移除，或以雜湊值取代」未定案；實作暫採**移除**（先過 P1-04） | A) 維持移除（最簡單、隱私最強）B) 新增 `data.sensitive_action: remove\|hash`，hash＝SHA-256 前 12 碼（可追蹤同一人但不揭露身分） |
| 2026-12-18 | reference_values.yaml 檔頭 | 參考值以 R 4.3.3／survival 3.5.8／pROC 1.18.5 實測；本機與 CI 為 R 4.6.2／pROC 1.19.1，數字可能略有版本差異。**已發生的實差**：DeLong 兩曲線比較 p 由 0.108533（pROC 1.18.5）變 0.114239（1.19.1）；其餘參考值（清理計數、KM、log-rank、Cox、兩個 AUC）皆於 R 4.6.2 以 1e-6 通過 | A) 以鎖定版本重實測並更新 yaml（建議，保持單一真值）B) 放寬 DeLong p 容差至 1e-2 並在 yaml 註明版本（目前測試採此法） |
| 2026-12-18 | test_selection_rules.yaml acceptance、SA §6 | P1-07 模擬（10,000 次×情境，見 docs/p1-07_rules_simulation.md）：第一類錯誤率 27/40 達標、檢定力 36/40 達標。**所有未達標情境皆為變異數比 4**：C2 強制 Wilcoxon 的情境下，偏態×變異數不等使第一類錯誤率膨脹至 0.10–0.72（常態 8/4 亦邊界超標 0.0608）；檢定力 4 個未達標亦同因（Wilcoxon 在變異數不等下檢定力崩潰）。 Welch t 在同情境雖多達標，但偏態×變異數不等×小樣本（n=8/15）時亦超過 0.06——顯示此為規則結構與檢定本質限制，調整 min_n／skew_abs_max 等門檻無法解決 | A) 規則集加入變異數比檢查：組間變異數比 > 2（如以穩健 IQR 比估計）時，即使偏態也改用 Welch t 並於軌跡註明「偏態但變異數不等，改用 Welch t（對平均數推論）」B) 維持現狀，但偵測到「偏態×組間變異數比 > 2」時於報告 warnings 明示第一類錯誤率可能膨脹，由使用者以 tests 覆寫 C) 限縮規則集適用範圍宣告：變異數近相等情境；vr=4 自 acceptance 情境移除（需修改已決事項驗收標準，須使用者同意） |
| 2026-12-18 | module_contracts 4.1、config.schema table_one | `table_one.paired = true` 時需要配對識別欄位（同一受試者的前後量測），但 schema 未定義此欄位；實作暫以警示＋獨立樣本檢定呈現 | A) table_one 新增 `pair_id: string` 欄位（必要時配對）B) 移除 paired 旗標，配對比較留給之後的模組 C) paired=true 時直接報設定錯誤（exit 1） |
| 2026-12-18 | reference_values.yaml cox.hr | 參考值的係數鍵採原型英文標籤（sex_male、ecog_ge2、ph_karno）；正式管線清理後層級為中文（係數名 sex男、ecog_grp≥2、ph.karno），測試以對照表轉換比對 | A) 維持現狀（對照表放測試端）B) reference_values.yaml 鍵改為正式管線的係數名（sex男、ecog_grp≥2）C) zs_cox 的 HR 表另產生 ASCII 相容 term_id 欄（如 make.names＋全形字元轉換）供測試與報告引用 |
