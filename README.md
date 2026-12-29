# MÔI TRƯỜNG THỰC HÀNH & KIỂM TRA BIG DATA (HADOOP + HIVE + SPARK)

Bộ cấu hình Docker Compose dựng cụm phân tán gồm **01 Master (`hadoop-master`) + 01 Worker (`hadoop-worker1`)** trên cùng một máy vật lý (Windows Docker Desktop/WSL2 hoặc macOS), tích hợp sẵn **HDFS, YARN, Apache Hive 3.1.3 và Apache Spark 3.5.3 (PySpark)**, đáp ứng đầy đủ Câu 1, Câu 2 và Câu 3 của đề kiểm tra.

## 1. Cấu trúc thư mục
- `Dockerfile`: Đóng gói Ubuntu 22.04, OpenJDK 8, Hadoop 3.3.6, Hive 3.1.3, Spark 3.5.3, Python 3 (NumPy, Pandas).
- `compose.yaml`: Khởi chạy 2 node (`hadoop-master` và `hadoop-worker1`), cố định tài nguyên **2 CPU & 2.5 GB RAM** cho mỗi container.
- `config/`: Các tệp cấu hình `core-site.xml`, `hdfs-site.xml`, `yarn-site.xml`, `hive-site.xml`, `workers` và script khởi động `start-cluster.sh`.
- `work/`: Thư mục dùng chung giữa máy thật và cả 2 container (nơi đặt `shop_transactions.csv`, `cau2_hive.hql`, `cau3_logistic.py`).

## 2. Hướng dẫn khởi động cụm
1. Tạo thư mục con `work` (nếu chưa có) và đặt tệp dữ liệu `shop_transactions.csv` vào trong `work/`.
2. Mở Terminal / PowerShell tại thư mục chứa `compose.yaml` và chạy:
   ```bash
   docker compose up -d --build
   ```
   *(Lần đầu build image mất khoảng 3–5 phút để tải Hadoop, Hive và Spark; các lần sau khởi động chỉ mất 3 giây).*
3. Truy cập vào container `hadoop-master` và chạy lệnh khởi động toàn bộ dịch vụ cụm:
   ```bash
   docker exec -it hadoop-master bash
   start-cluster.sh
   ```
4. Mở trình duyệt trên máy thật để kiểm tra trạng thái hoạt động:
   - **HDFS NameNode UI:** `http://localhost:9870` (mục *Datanodes* có `hadoop-worker1`)
   - **YARN ResourceManager UI:** `http://localhost:8088`
   - **Spark Master UI:** `http://localhost:8080` (hiển thị 1 Worker `ALIVE`, địa chỉ Master: `spark://hadoop-master:7077`)

## 3. Lệnh thực hành nhanh cho từng câu
- **Câu 1 (Đưa dữ liệu vào HDFS):**
  ```bash
  hdfs dfs -mkdir -p /exam/MSSV/input
  hdfs dfs -put -f /workspace/shop_transactions.csv /exam/MSSV/input/
  hdfs dfs -ls /exam/MSSV/input
  ```
- **Câu 2 (Chạy kịch bản Apache Hive):**
  ```bash
  hive -f /workspace/cau2_hive.hql
  ```
- **Câu 3 (Chạy Spark MLlib ở 2 chế độ với cùng 2 CPU lõi xử lý):**
  - Chế độ **Local (`local[2]`)**:
    ```bash
    spark-submit --master local[2] --driver-memory 1536m /workspace/cau3_logistic.py
    ```
  - Chế độ **Cluster (`spark://hadoop-master:7077`)**:
    ```bash
    spark-submit --master spark://hadoop-master:7077 --driver-memory 1g --executor-memory 1536m --total-executor-cores 2 /workspace/cau3_logistic.py
    ```

## 4. Dừng cụm sau khi hoàn thành
```bash
exit
docker compose down
```
