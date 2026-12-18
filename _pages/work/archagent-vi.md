---
published: false
layout: case-study
project: archagent
title: "Phân tích dự án: ArchAgent, từ một yêu cầu hay bản phác thảo đến ngôi nhà 3D"
description: "Cách tôi xây dựng ArchAgent, một nền tảng LLM đa agent biến mô tả bằng lời hoặc bản phác thảo thành mô hình 3D quy mô một ngôi nhà, dựng trong Blender và hiển thị trong trình xem 3D ngay trên trình duyệt."
lang: vi
locale: vi_VN
ref: case-study-archagent
permalink: /vi/work/archagent/
---

## Bài toán

Đi từ một đoạn mô tả ngôi nhà, hay một bản phác thảo sơ bộ, đến một mô hình 3D có thể xoay xem mọi phía là công việc dựng hình thủ công. Một mô hình chat đa năng có thể mô tả ngôi nhà, thậm chí viết được code dựng hình, nhưng tự nó không kiểm tra tường có đỡ nổi mái hay không, bố cục có tuân theo quy chuẩn xây dựng hay không, và thứ nó trả về là văn bản, không phải một mô hình bạn mở ra và chỉnh sửa được.

Tôi muốn có một hệ thống mà bạn chỉ cần mô tả ngôi nhà mình hình dung, bằng lời hoặc bằng bản phác thảo, và nhận lại phần vỏ kiến trúc 3D đã được cân nhắc theo cách một nhóm thiết kế nhỏ vẫn làm.

## Những gì tôi đã xây dựng

ArchAgent là một nền tảng đa agent thực hiện trọn con đường đó: **yêu cầu hoặc bản phác thảo → một nhóm agent LLM → bản đặc tả ngôi nhà có kiểu dữ liệu rõ ràng → mô hình dựng trong Blender → trình xem và chỉnh sửa 3D ngay trên trình duyệt.**

- **Một nhóm agent chuyên trách.** Năm agent cùng làm việc trong mỗi lượt chat, mỗi agent một nhiệm vụ: Kiến trúc sư, Kỹ sư kết cấu, agent Kiểm tra quy chuẩn, Lập trình viên Blender và Người lập hồ sơ thi công. Tôi điều phối chúng bằng LangGraph, nên trách nhiệm và điểm bàn giao của từng agent được thể hiện rõ ràng thay vì bị chôn trong một prompt dài duy nhất.
- **Một bản đặc tả có kiểu dữ liệu ở giữa.** Các agent không chuyền cho nhau văn bản tự do. Chúng thống nhất một bản đặc tả ngôi nhà có kiểu dữ liệu rõ ràng, và chỉ bản đặc tả đó được đem đi dựng. Nhờ vậy những phân tích về kết cấu và quy chuẩn luôn gắn với chính mô hình được dựng ra.
- **Một mô hình 3D thật.** Một dịch vụ worker riêng giữ Blender luôn chạy phía sau một API và dựng mô hình từ bản đặc tả, nên kết quả là hình học thật, không phải một hình minh họa.
- **Trình xem ngay trên trình duyệt.** Dịch vụ web cung cấp trình xem và chỉnh sửa viết bằng React Three Fiber, nên bạn xem và điều chỉnh kết quả ngay trên trình duyệt mà không cần cài đặt gì. Các thiết kế được lưu trong một thư viện.
- **Vượt ra ngoài màn hình.** Nền tảng có thể xuất file sẵn sàng để in và chế tạo, và có thể lấy một bức ảnh làm điểm khởi đầu cho cảnh 3D. Việc kết nối với máy in 3D là tùy chọn, có tài liệu riêng mô tả các rủi ro bảo mật và những yêu cầu mà hệ thống sẽ từ chối.

Toàn bộ nền tảng chạy dưới dạng hai dịch vụ Docker: một dịch vụ web gồm FastAPI, FastMCP, các agent LangGraph, thư viện thiết kế và trình xem, cùng với worker Blender.

## Vai trò của tôi

Tôi là tác giả của ArchAgent. Tôi thiết kế pipeline agent và bản đặc tả mà các agent dùng chung, xây dựng worker Blender, API và trình xem trên trình duyệt, đồng thời đóng gói và phát hành nó.

## Kết quả

ArchAgent hoạt động trọn vẹn từ đầu đến cuối: đưa vào một yêu cầu hoặc bản phác thảo, và nhận về một mô hình 3D quy mô ngôi nhà mà bạn có thể xem, chỉnh sửa trên trình duyệt và xuất ra để chế tạo. Nó được phát hành theo từng phiên bản có gắn tag, ai cũng có thể tự host trên một máy chủ Linux bằng Docker Compose, kèm hướng dẫn triển khai bao gồm reverse proxy, sao lưu, nâng cấp và xử lý sự cố, cùng changelog và lộ trình phát triển công khai. Dự án vẫn đang được phát triển tích cực.

Mã nguồn là riêng tư. Nếu bạn muốn xem nó hoạt động, tôi sẵn lòng demo hoặc trình bày chi tiết cách nó được xây dựng.

## Điều này có ý nghĩa gì với dự án của bạn

Đây là kiểu công việc LLM tôi làm cho khách hàng: không phải một khung chat đặt trên một mô hình, mà là các agent có trách nhiệm rõ ràng, dùng công cụ thật, thống nhất đầu ra có cấu trúc mà phần mềm của bạn có thể tin cậy, và kết thúc bằng thứ người dùng của bạn nhìn thấy và sử dụng được. Và nó được xây dựng để triển khai và vận hành thật, không chỉ để trình diễn.
