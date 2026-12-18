# SPDX-License-Identifier: MIT
# OPEN_QUESTIONS.md — 規格未定義／矛盾之處，依 AGENTS.md 工作流程記錄，由使用者決定後回寫 SA。

| 日期 | 相關章節 | 問題 | 建議選項 |
| --- | --- | --- | --- |
| 2026-12-18 | SA §9 隱私、module_contracts 2.3 | `data.sensitive` 的處理寫「移除，或以雜湊值取代」未定案；實作暫採**移除**（先過 P1-04） | A) 維持移除（最簡單、隱私最強）B) 新增 `data.sensitive_action: remove\|hash`，hash＝SHA-256 前 12 碼（可追蹤同一人但不揭露身分） |
| 2026-12-18 | reference_values.yaml 檔頭 | 參考值以 R 4.3.3／survival 3.5.8／pROC 1.18.5 實測；本機與 CI 為 R 4.6.2／pROC 1.19.1，數字可能略有版本差異 | A) 以鎖定版本重實測並更新 yaml（建議，保持單一真值）B) 放寬容差至 1e-4 並在 yaml 註明版本 |
