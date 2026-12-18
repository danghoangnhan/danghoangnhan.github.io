---
layout: case-study
project: pathway-connectors
title: "案例研究：為 Pathway 打造 SQL Server 與 RabbitMQ 連接器"
description: "我如何在 Pathway 的 Rust 引擎中加入 Microsoft SQL Server 與 RabbitMQ Streams 連接器，附上 Python API、整合測試與範例，並讓兩者都被上游專案合併。"
lang: zh
locale: zh_TW
ref: case-study-pathway-connectors
permalink: /zh/work/pathway-connectors/
---

## 問題

[Pathway](https://github.com/pathwaycom/pathway) 是一個開源的串流資料處理框架：您用 Python 描述資料管線，由 Rust 引擎在新資料進來時持續更新結果。資料管線的價值取決於它能讀寫哪些系統，而當時有兩個常見的系統還不支援。

- **Microsoft SQL Server。** 許多公司把營運資料放在 SQL Server，但 Pathway 無法讀取其中的變更，也無法把結果寫回去。我先開了[一個 issue](https://github.com/pathwaycom/pathway/issues/204) 提議加入這個連接器，然後親自把它寫出來。
- **RabbitMQ。** RabbitMQ 連接器本來就在 Pathway 維護團隊自己的開發路線圖上，是[一個尚待實作的 issue](https://github.com/pathwaycom/pathway/issues/163)。

## 我做了什麼

兩個連接器都實作在 Pathway 的 Rust 引擎中，上面再包一層精簡的 Python API，因此它們的用法與 Pathway 既有的連接器一致：同樣的靜態（static）與串流（streaming）模式，同樣的 schema 定義方式。

**SQL Server**（[pathway#205](https://github.com/pathwaycom/pathway/pull/205)），以 `pw.io.mssql` 使用：

- 透過純 Rust 的用戶端與 SQL Server 溝通，執行的機器不需要安裝 ODBC 驅動程式，部署到一般的 Linux 容器也很單純。
- 讀取有兩種模式。簡易模式定期輪詢資料表，並與上一次的快照比對，適用於任何版本的 SQL Server。串流模式則追蹤 SQL Server 的 Change Data Capture，新增、修改、刪除在發生時就會送達，不必重新讀取整張表。
- 寫入同樣有兩種模式：保留每一筆變更的完整歷史，或維護一張隨時反映最新狀態的資料表，依主鍵以 upsert 更新。
- 把 SQL Server 的欄位型別對應到 Pathway 的型別，包括缺值（NULL）。
- 附有在 Docker 中對真實 SQL Server 執行的整合測試，以及可以從頭跑到尾的範例專案。

**RabbitMQ**（[pathway#207](https://github.com/pathwaycom/pathway/pull/207)），以 `pw.io.rabbitmq` 使用：

- 直接從 Rust 引擎讀寫 RabbitMQ Streams。
- 支援 JSON、純文字與原始格式的訊息、TLS 連線、訊息的鍵與中繼資料，也能以多個 reader 平行讀取。`simple_read` 捷徑讓常見情境只需幾行程式。
- 附有整合測試和完整的範例管線：producer 發送訊息，Pathway 讀取、驗證、轉換並合併這些訊息，再把補充後的結果寫入 PostgreSQL。

## 審查與合併

兩個 pull request 都經過 Pathway 維護者的審查。對於 SQL Server 連接器，維護者認為實作扎實，並規劃將它整合進來。在進入主線之前，它還需要兩件只能在公司內部完成的事：納入他們定期執行、出問題時會通知團隊的內部測試框架，以及設立專屬的授權範圍（licensing scope）。因此它先被合併到一個專用分支，由維護者在那裡完成這些工作。

RabbitMQ 的 pull request 起初與最新的 main 分支有合併衝突。我解決了這些衝突，並讓所有 CI 檢查都通過。由於變更規模較大，維護團隊同樣分兩步合併：先合併到獨立分支，接上內部測試流程，穩定後再併入主線。

## 成果

兩個 pull request 都已合併，兩個連接器也都已收錄在 Pathway 的正式版本中，並在其 changelog 中列為新增的連接器。現在任何使用 Pathway 的人，都能從 SQL Server 與 RabbitMQ 串流讀取資料，並寫回 SQL Server，不必自己撰寫整合程式。維護團隊在之後的版本中持續改進這兩個連接器，這正是交付程式碼後最希望看到的結果。

## 這對您的專案代表什麼

這正是我為客戶做的資料管線工作：把您已在運作的系統接到您需要的資料管線上，使用管線本身的程式語言，搭配對真實服務執行的測試，以及讓您的團隊可以直接上手的範例。這也是我在別人的程式碼庫中工作的方式：遵循既有慣例、回應審查意見，交出維護者願意接手的程式碼。
