FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive
ENV HADOOP_HOME=/usr/local/hadoop
ENV HIVE_HOME=/usr/local/hive
ENV SPARK_HOME=/usr/local/spark
ENV PATH=$PATH:$HADOOP_HOME/bin:$HADOOP_HOME/sbin:$HIVE_HOME/bin:$SPARK_HOME/bin:$SPARK_HOME/sbin

# Cài đặt OpenJDK 8 (tương thích tốt nhất cho cả Hadoop 3.3 + Hive 3.1.3 + Spark 3.5), SSH và Python 3
RUN apt-get update && apt-get install -y --no-install-recommends \
    openjdk-8-jdk-headless openssh-server openssh-client wget tar ca-certificates \
    python3 python3-pip python3-numpy python3-pandas && \
    apt-get clean && rm -rf /var/lib/apt/lists/*

# Tự động cấu hình JAVA_HOME cho cả kiến trúc x86_64 (amd64) và Apple Silicon (arm64)
RUN ln -s /usr/lib/jvm/java-8-openjdk-* /usr/lib/jvm/java-8-openjdk
ENV JAVA_HOME=/usr/lib/jvm/java-8-openjdk
ENV PATH=$PATH:$JAVA_HOME/bin

# Cấu hình SSH không mật khẩu nội bộ cụm
RUN mkdir -p /var/run/sshd && \
    ssh-keygen -t rsa -P "" -f /root/.ssh/id_rsa && \
    cat /root/.ssh/id_rsa.pub >> /root/.ssh/authorized_keys && \
    chmod 600 /root/.ssh/authorized_keys && \
    echo "StrictHostKeyChecking no" >> /etc/ssh/ssh_config

# Tải và cài đặt Hadoop 3.3.6, Apache Hive 3.1.3 và Apache Spark 3.5.3
RUN wget --show-progress --timeout=30 --tries=3 https://dlcdn.apache.org/hadoop/common/hadoop-3.3.6/hadoop-3.3.6.tar.gz && \
    tar -xzf hadoop-3.3.6.tar.gz && mv hadoop-3.3.6 $HADOOP_HOME && rm hadoop-3.3.6.tar.gz && \
    wget -q https://archive.apache.org/dist/hive/hive-3.1.3/apache-hive-3.1.3-bin.tar.gz && \
    tar -xzf apache-hive-3.1.3-bin.tar.gz && mv apache-hive-3.1.3-bin $HIVE_HOME && rm apache-hive-3.1.3-bin.tar.gz && \
    wget -q https://archive.apache.org/dist/spark/spark-3.5.3/spark-3.5.3-bin-hadoop3.tgz && \
    tar -xzf spark-3.5.3-bin-hadoop3.tgz && mv spark-3.5.3-bin-hadoop3 $SPARK_HOME && rm spark-3.5.3-bin-hadoop3.tgz

# Xử lý xung đột thư viện Guava giữa Hadoop 3.3.6 và Hive 3.1.3
RUN rm -f $HIVE_HOME/lib/guava-19.0.jar && \
    cp $HADOOP_HOME/share/hadoop/common/lib/guava-*.jar $HIVE_HOME/lib/

# Cấu hình biến môi trường Hadoop & phân quyền root trong container
RUN echo "export JAVA_HOME=$JAVA_HOME" >> $HADOOP_HOME/etc/hadoop/hadoop-env.sh && \
    echo "export HADOOP_HEAPSIZE_MAX=512m" >> $HADOOP_HOME/etc/hadoop/hadoop-env.sh && \
    echo "export HDFS_NAMENODE_USER=root" >> $HADOOP_HOME/etc/hadoop/hadoop-env.sh && \
    echo "export HDFS_DATANODE_USER=root" >> $HADOOP_HOME/etc/hadoop/hadoop-env.sh && \
    echo "export HDFS_SECONDARYNAMENODE_USER=root" >> $HADOOP_HOME/etc/hadoop/hadoop-env.sh && \
    echo "export YARN_RESOURCEMANAGER_USER=root" >> $HADOOP_HOME/etc/hadoop/hadoop-env.sh && \
    echo "export YARN_NODEMANAGER_USER=root" >> $HADOOP_HOME/etc/hadoop/hadoop-env.sh

# Sao chép các tệp cấu hình cụm (HDFS, YARN, Hive, Spark)
COPY config/core-site.xml $HADOOP_HOME/etc/hadoop/core-site.xml
COPY config/hdfs-site.xml $HADOOP_HOME/etc/hadoop/hdfs-site.xml
COPY config/yarn-site.xml $HADOOP_HOME/etc/hadoop/yarn-site.xml
COPY config/workers $HADOOP_HOME/etc/hadoop/workers
COPY config/workers $SPARK_HOME/conf/workers
COPY config/hive-site.xml $HIVE_HOME/conf/hive-site.xml
COPY config/start-cluster.sh /usr/local/bin/start-cluster.sh
RUN chmod +x /usr/local/bin/start-cluster.sh

WORKDIR /workspace
CMD ["/usr/sbin/sshd", "-D"]
