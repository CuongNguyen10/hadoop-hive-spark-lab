#!/bin/bash
set -e

echo "=== 1. Kiem tra va dinh dang HDFS (chi chay lan dau) ==="
if [ ! -d "/data/hdfs/namenode/current" ]; then
    mkdir -p /data/hdfs/namenode
    hdfs namenode -format -force
fi

echo "=== 2. Khoi dong HDFS va YARN ==="
start-dfs.sh
start-yarn.sh

echo "=== 3. Khoi tao thu muc Hive tren HDFS va Metastore (chi chay lan dau) ==="
hdfs dfs -mkdir -p /tmp /user/hive/warehouse
hdfs dfs -chmod -R 777 /tmp /user/hive/warehouse

if [ ! -d "/data/hive/metastore_db" ]; then
    mkdir -p /data/hive
    cd /data/hive && schematool -dbType derby -initSchema
fi

echo "=== 4. Khoi dong Spark Master va Worker ==="
$SPARK_HOME/sbin/start-master.sh
$SPARK_HOME/sbin/start-workers.sh

echo "=================================================================="
echo "CUM DA SAN SANG!"
echo " - HDFS NameNode UI : http://localhost:9870"
echo " - YARN RM UI       : http://localhost:8088"
echo " - Spark Master UI  : http://localhost:8080 (Master URL: spark://hadoop-master:7077)"
echo "=================================================================="
