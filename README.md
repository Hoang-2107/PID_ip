# Đề tài 68 – Bộ điều khiển PID số nguyên Q8.8 có giới hạn tích phân

## 1. Giới thiệu

Đề tài thiết kế bộ điều khiển PID trên FPGA, dùng hệ số Kp, Ki, Kd dạng dấu phẩy tĩnh Q8.8. Lõi PID được đóng gói thành IP AXI4-Lite và tích hợp vào hệ thống MicroBlaze. Chương trình C trên Vitis điều khiển IP và gửi kết quả về máy tính qua UART.

Phép toán thực hiện:

```
e[n] = setpoint - feedback
I[n] = clamp(I[n-1] + Ki*e[n], -I_LIM, +I_LIM)
u[n] = sat(round(Kp*e[n] + I[n] + Kd*(e[n] - e[n-1])), OUT_MIN, OUT_MAX)
```

Giới hạn tích phân ngăn khâu I cộng dồn quá mức khi ngõ ra đã bão hòa, nhờ đó giảm vọt lố.

## 2. Công cụ và phần cứng

- FPGA: Digilent Arty A7-35T.
- Vivado 2026.1 – thiết kế RTL, đóng gói IP, Block Design và mô phỏng.
- Vitis 2026.1 – lập trình MicroBlaze (standalone).
- Verilog, SystemVerilog (testbench) và C.
- UART: 9600 baud, 8 bit dữ liệu, không parity, 1 stop bit (8N1).

## 3. Cấu trúc project

```
PID_ip/
├── rtl/
│   ├── pid_ip.v         # Lõi PID
│   └── pid_axi.v        # Lớp giao tiếp AXI4-Lite
├── tb/
│   ├── tb_pid_ip.sv     # Kiểm tra lõi, so với mô hình tham chiếu
│   └── tb_pid_axi.sv    # Kiểm tra giao tiếp AXI4-Lite
├── sw/main.c            # Chương trình C chạy trên MicroBlaze
├── scripts/
│   ├── build.tcl        # Tạo IP, Block Design, bitstream, XSA
│   └── make_app.py      # Tạo platform và ứng dụng Vitis
├── vitis_ws/            # Mã nguồn ứng dụng Vitis
├── results/             # Ảnh mô phỏng, timing, UART và kit
├── Bao_cao_PID_Q88.pdf  # Báo cáo
└── pid_soc.xsa          # Phần cứng xuất từ Vivado
```

## 4. Bản đồ thanh ghi

| Địa chỉ | Tên     | Truy cập  | Chức năng                                          |
| ---------- | -------- | ---------- | ---------------------------------------------------- |
| 0x00       | CTRL     | Ghi        | bit 0: start, bit 1: clear                           |
| 0x00       | CTRL     | Đọc      | bit 0: done, bit 1: busy, bit 2: i_sat, bit 3: u_sat |
| 0x04       | SETPOINT | Đọc/Ghi  | Giá trị đặt                                      |
| 0x08       | FEEDBACK | Đọc/Ghi  | Giá trị đo                                        |
| 0x0C       | KP       | Đọc/Ghi  | Hệ số Kp (Q8.8)                                    |
| 0x10       | KI       | Đọc/Ghi  | Hệ số Ki (Q8.8)                                    |
| 0x14       | KD       | Đọc/Ghi  | Hệ số Kd (Q8.8)                                    |
| 0x18       | I_LIM    | Đọc/Ghi  | Giới hạn tích phân                               |
| 0x1C       | OUT_MIN  | Đọc/Ghi  | Giới hạn dưới ngõ ra                            |
| 0x20       | OUT_MAX  | Đọc/Ghi  | Giới hạn trên ngõ ra                             |
| 0x24       | U        | Chỉ đọc | Tín hiệu điều khiển                             |

## 5. Cách chạy

1. Sửa đường dẫn board files (`board.repoPaths`) trong `scripts/build.tcl` cho đúng máy của bạn.
2. Tạo phần cứng: `vivado -mode batch -source scripts/build.tcl`
3. Xóa thư mục `vitis_ws` cũ, rồi tạo ứng dụng: `vitis -s scripts/make_app.py`
4. Mở cổng COM ở 9600 baud, sau đó chạy `pid_demo` trong Vitis.

## 6. Nguyên lý hoạt động

Hệ số Q8.8 là số 16 bit có dấu, 8 bit thấp là phần lẻ. Giá trị thực bằng giá trị lưu chia cho 256, ví dụ Kp = 1,5 được lưu là 384. Miền biểu diễn từ -128 đến 127,996.

MicroBlaze ghi giá trị đo vào FEEDBACK rồi ghi START. Lõi dùng máy trạng thái 6 trạng thái (IDLE, P, I, D, SUM, OUT) và một phép nhân dùng chung. Sau 5 chu kỳ clock, lõi cập nhật U và bật cờ DONE. Lệnh CLEAR xóa tích phân và mẫu trước.

Địa chỉ cơ sở của IP trong hệ thống: `0x00010000`, vùng địa chỉ 4 KB.

## 7. Mô phỏng

Có thể chạy testbench bằng Vivado Simulator hoặc Icarus Verilog:

```bash
iverilog -g2012 -o tb_ip.vvp tb/tb_pid_ip.sv rtl/pid_ip.v
vvp tb_ip.vvp
iverilog -g2012 -o tb_axi.vvp tb/tb_pid_axi.sv rtl/pid_axi.v rtl/pid_ip.v
vvp tb_axi.vvp
```

| Testbench      | Số phép kiểm tra | Kết quả |
| -------------- | ------------------: | --------- |
| `tb_pid_ip`  |              46 067 | PASS      |
| `tb_pid_axi` |               2 911 | PASS      |

![Dạng sóng mô phỏng](results/mo_phong.png)

## 8. Kiểm thử trên kit

Chương trình tự chạy hai phần sau khi nạp:

1. Kiểm tra khâu P: 1,5 × 100, kết quả U = 150.
2. Chạy vòng kín với đối tượng bậc nhất mô phỏng bằng C, giá trị đặt 1000, so sánh hai mức giới hạn tích phân.

| Chỉ tiêu                                   | I_LIM = 32767 | I_LIM = 1050 |
| -------------------------------------------- | ------------: | -----------: |
| Giá trị đỉnh                             |          1164 |         1011 |
| Độ vọt lố                                |        16,4 % |        1,1 % |
| Thời gian xác lập (±2 %), từ mô phỏng |      331 mẫu |     113 mẫu |
| Giá trị cuối                              |          1000 |         1000 |

Các giá trị in qua UART trùng từng số với mô phỏng.

![Kết quả UART](results/uart_kit.png)

![Kit Arty A7-35T](results/kit.jpg)

## 9. Tài nguyên và timing

| Chỉ tiêu       | Giá trị                         |
| ---------------- | --------------------------------- |
| Lõi PID         | 270 LUT, 274 FF, 2 DSP            |
| Toàn hệ thống | 1666 LUT, 1722 FF, 2 DSP, 16 BRAM |
| Clock            | 100 MHz, WNS = +0,800 ns          |
| Độ trễ lõi   | 5 chu kỳ (50 ns)                 |

![Báo cáo timing](results/timing.png)

## 10. Báo cáo

Xem chi tiết trong [báo cáo PDF](Bao_cao_PID_Q88.pdf).

## 11. Tác giả

Ngô Trường Hoàng – Học viện Kỹ thuật Mật mã
