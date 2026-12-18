---
layout: case-study
project: multicam-edge-ai
title: "Phân tích dự án: phát hiện, theo dõi và đếm đối tượng đa camera tại edge"
description: "Cách tôi xây dựng một nền tảng edge AI đa camera: phát hiện, theo dõi, đếm đối tượng và ước lượng tư thế trên nhiều luồng RTSP bằng YOLOv8 và ByteTrack, chạy trên NVIDIA Jetson với TensorRT và DeepStream, và báo cáo metrics theo từng camera lên Prometheus và Grafana."
lang: vi
locale: vi_VN
ref: case-study-multicam-edge-ai
permalink: /vi/work/multicam-edge-ai/
---

## Bài toán

Một camera kèm một mô hình phát hiện đối tượng là một dự án nhỏ cuối tuần. Một địa điểm có nhiều camera lại là bài toán khác hẳn. Mỗi luồng video rớt và kết nối lại theo nhịp riêng, mỗi camera cần vạch đếm và vùng đếm riêng, và việc nạp một bản mô hình cho mỗi camera làm tốn bộ nhớ mà một thiết bị edge nhỏ không có. Thường thì kết quả là mỗi camera một script, sao chép rồi sửa, và không có cái nhìn chung nào về việc từng camera đang hoạt động ra sao.

Tôi muốn có một nền tảng duy nhất chạy toàn bộ camera của một địa điểm từ một file cấu hình, trên phần cứng đặt ngay cạnh camera, và cho bạn biết tình trạng của từng camera.

## Những gì tôi đã xây dựng

**Một runtime cho nhiều camera.** Mỗi camera được khai báo trong một file YAML, với cấu hình riêng của từng camera được gộp lên trên các giá trị mặc định chung. Một camera manager chạy mỗi camera như một instance riêng, có luồng đọc video, tracker và bộ đếm riêng, nên trạng thái của camera này không bao giờ lẫn sang camera khác. Luồng RTSP được đọc trong các thread tự động kết nối lại khi camera bị rớt. Các detector nằm trong một pool dùng chung theo từng mô hình, nên các camera dùng cùng mô hình chỉ chia sẻ một bản, và một lớp micro-batching gom các khung hình lại trước khi đưa vào detector.

**Phát hiện, theo dõi, đếm và tư thế.** Phần phát hiện dùng YOLOv8, mọi kích cỡ từ nano đến extra-large, với ngưỡng confidence và IoU tùy chỉnh. ByteTrack gán cho mỗi đối tượng một ID ổn định trong camera của nó, và bộ đếm biến các track đó thành số đếm theo vạch (line-crossing) và theo vùng (zone) cho từng camera. Một module ước lượng tư thế phát hiện các điểm mốc cơ thể theo chuẩn COCO trên cùng các khung hình.

**Thiết kế cho edge.** Mô hình được xuất sang ONNX và TensorRT, và nền tảng có sẵn Docker image cho NVIDIA Jetson Nano, Xavier và Orin. Ngoài ra còn có phần tích hợp DeepStream, chạy pipeline dưới dạng các bước GStreamer và nvinfer được tăng tốc phần cứng. Một module nhận diện phần cứng kiểm tra thiết bị có những bộ tăng tốc nào (CUDA, TensorRT, ONNX Runtime), để cùng một mã nguồn chọn đúng hướng chạy trên GPU máy trạm hay trên Jetson.

## Triển khai và giám sát

Nền tảng chạy như một dịch vụ FastAPI. API cho phép thêm, sửa và xóa camera, bật và tắt từng camera, và đọc thống kê của từng camera, tất cả qua HTTP.

Mọi thứ được đóng gói bằng Docker Compose. Profile cơ bản chỉ khởi động API, giúp thiết bị nhỏ luôn gọn nhẹ. Một profile giám sát riêng bổ sung Prometheus và Grafana: mọi metric đều mang nhãn camera, nên dashboard Grafana hiển thị từng camera riêng biệt. Mã nguồn được kiểm tra lint, kiểm tra kiểu và có bộ kiểm thử tự động.

## Vai trò của tôi

Đây là dự án của riêng tôi, và tôi xây dựng nó từ đầu đến cuối với vai trò lập trình viên chính: runtime đa camera, các module phát hiện, theo dõi, đếm và ước lượng tư thế, các hướng chạy ONNX, TensorRT và DeepStream cho Jetson, API, cùng phần thiết lập Docker và giám sát.

## Kết quả

Kết quả là một nền tảng duy nhất thay cho mỗi camera một script: thêm camera chỉ là thay đổi cấu hình, các camera dùng chung mô hình thay vì mỗi camera tự nạp một bản, cùng một mã nguồn chạy trên máy phát triển lẫn trên Jetson, và thống kê của mọi camera nằm ở một chỗ, qua API và dashboard.

## Điều này có ý nghĩa gì với dự án của bạn

Đây là kiểu công việc thị giác máy tính và edge AI tôi làm cho khách hàng: đưa một mô hình chạy được trong notebook thành một hệ thống chạy trên camera và phần cứng của bạn, tự kết nối lại khi luồng video bị rớt, và cho bạn thấy từng camera đang hoạt động ra sao. Mã nguồn là riêng tư, nhưng tôi sẵn lòng cho bạn xem demo hoặc trình bày chi tiết.
