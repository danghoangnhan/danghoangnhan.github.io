---
layout: case-study
project: pathway-connectors
title: "Phân tích dự án: connector SQL Server và RabbitMQ cho Pathway"
description: "Cách tôi bổ sung connector Microsoft SQL Server và RabbitMQ Streams vào engine Rust của Pathway, kèm API Python, kiểm thử tích hợp và ví dụ, và được merge cả hai vào dự án gốc."
lang: vi
locale: vi_VN
ref: case-study-pathway-connectors
permalink: /vi/work/pathway-connectors/
---

## Bài toán

[Pathway](https://github.com/pathwaycom/pathway) là một framework mã nguồn mở để xử lý luồng dữ liệu: bạn mô tả pipeline bằng Python, và một engine viết bằng Rust giữ cho kết quả luôn được cập nhật khi dữ liệu mới đến. Một pipeline chỉ hữu ích khi nó đọc và ghi được vào những hệ thống bạn đang dùng, và Pathway còn thiếu hai hệ thống phổ biến.

- **Microsoft SQL Server.** Nhiều doanh nghiệp lưu dữ liệu vận hành trong SQL Server, nhưng Pathway chưa có cách nào đọc các thay đổi từ đó hay ghi kết quả trở lại. Tôi mở [một issue](https://github.com/pathwaycom/pathway/issues/204) đề xuất connector này, rồi tự tay viết nó.
- **RabbitMQ.** Connector RabbitMQ đã nằm sẵn trong lộ trình phát triển của chính đội ngũ Pathway, dưới dạng [một issue đang mở](https://github.com/pathwaycom/pathway/issues/163) chờ người thực hiện.

## Những gì tôi đã xây dựng

Cả hai connector đều nằm trong engine Rust của Pathway, với một lớp API Python mỏng phía trên, nên chúng hoạt động giống các connector Pathway đã có: cùng chế độ tĩnh (static) và luồng (streaming), cùng cách khai báo schema.

**SQL Server** ([pathway#205](https://github.com/pathwaycom/pathway/pull/205)), dùng qua `pw.io.mssql`:

- Connector giao tiếp với SQL Server qua một thư viện client viết hoàn toàn bằng Rust, nên máy chạy không cần cài driver ODBC. Nhờ vậy việc triển khai trong một container Linux thông thường vẫn đơn giản.
- Việc đọc có hai chế độ. Chế độ đơn giản thăm dò bảng định kỳ và so sánh với ảnh chụp lần trước, chạy được trên mọi phiên bản SQL Server. Chế độ streaming theo dõi Change Data Capture của SQL Server, nên các thao tác thêm, sửa, xóa được nhận ngay khi xảy ra mà không phải đọc lại cả bảng.
- Việc ghi cũng có hai chế độ: lưu toàn bộ lịch sử thay đổi, hoặc giữ một bảng luôn phản ánh trạng thái hiện tại, cập nhật bằng upsert theo khóa chính.
- Connector ánh xạ các kiểu cột của SQL Server sang kiểu dữ liệu của Pathway, kể cả giá trị rỗng (NULL).
- Đi kèm là bộ kiểm thử tích hợp chạy trên một SQL Server thật trong Docker, và một dự án mẫu chạy trọn vẹn từ đầu đến cuối.

**RabbitMQ** ([pathway#207](https://github.com/pathwaycom/pathway/pull/207)), dùng qua `pw.io.rabbitmq`:

- Connector đọc và ghi RabbitMQ Streams trực tiếp từ engine Rust.
- Nó xử lý được tin nhắn dạng JSON, văn bản thuần và dữ liệu thô, kết nối TLS, khóa và metadata của tin nhắn, và có thể đọc song song bằng nhiều reader. Hàm tắt `simple_read` đáp ứng trường hợp phổ biến chỉ trong vài dòng.
- Đi kèm là kiểm thử tích hợp và một pipeline mẫu hoàn chỉnh: một producer gửi tin nhắn, Pathway đọc, kiểm tra, biến đổi và kết hợp chúng, rồi ghi kết quả đã được bổ sung vào PostgreSQL.

## Review và merge

Cả hai pull request đều được một maintainer của Pathway review. Với connector SQL Server, maintainer đánh giá phần cài đặt là vững chắc và lên kế hoạch tích hợp. Trước khi vào nhánh chính, nó cần hai việc chỉ có thể làm trong nội bộ công ty: một chỗ trong hệ thống kiểm thử nội bộ, vốn chạy định kỳ và cảnh báo đội ngũ khi có lỗi, và một phạm vi giấy phép (licensing scope) riêng. Vì vậy nó được merge vào một nhánh riêng, nơi maintainer hoàn thiện phần việc đó.

Pull request RabbitMQ ban đầu bị xung đột với nhánh main mới nhất. Tôi giải quyết các xung đột đó và đưa mọi bước kiểm tra CI về trạng thái đạt. Do thay đổi khá lớn, đội ngũ một lần nữa merge theo hai bước: trước tiên vào một nhánh riêng để chạy với hệ thống kiểm thử nội bộ, sau đó vào nhánh chính khi đã ổn định.

## Kết quả

Cả hai pull request đều đã được merge, và cả hai connector hiện có mặt trong các bản phát hành chính thức của Pathway, được ghi trong changelog là connector mới. Giờ đây bất kỳ ai dùng Pathway cũng có thể truyền dữ liệu từ SQL Server và RabbitMQ, và ghi trở lại SQL Server, mà không phải tự viết phần tích hợp. Đội ngũ Pathway vẫn tiếp tục cải thiện cả hai connector trong các bản phát hành sau, và đó chính là điều bạn mong muốn khi bàn giao mã nguồn.

## Điều này có ý nghĩa gì với dự án của bạn

Đây là kiểu công việc pipeline dữ liệu tôi làm cho khách hàng: kết nối những hệ thống bạn đang vận hành với pipeline bạn cần, bằng chính ngôn ngữ mà pipeline được viết, với kiểm thử chạy trên dịch vụ thật và ví dụ để đội ngũ của bạn bắt đầu ngay. Đó cũng là cách tôi làm việc trên mã nguồn của người khác: tôi tuân theo quy ước sẵn có, phản hồi review, và bàn giao mã nguồn mà người duy trì sẵn lòng tiếp nhận.
