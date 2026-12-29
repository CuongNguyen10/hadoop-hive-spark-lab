import argparse
import csv
import time

from pyspark.sql import SparkSession, functions as F
from pyspark.ml import Pipeline, PipelineModel
from pyspark.ml.feature import (
    StringIndexer, OneHotEncoder, VectorAssembler, StandardScaler
)
from pyspark.ml.classification import LogisticRegression, DecisionTreeClassifier
from pyspark.ml.evaluation import MulticlassClassificationEvaluator

MSSV = "2001230069"
HIVE_CLEAN_ROWS = 990321
INPUT = f"hdfs://hadoop-master:9000/exam/{MSSV}/input/shop_transactions.csv"
MODEL_OUT = f"hdfs://hadoop-master:9000/exam/{MSSV}/output/q3_best_model"

parser = argparse.ArgumentParser()
parser.add_argument("--mode", choices=["local", "cluster"], required=True)
args = parser.parse_args()

spark = SparkSession.builder.appName(f"Exam2-{args.mode}").getOrCreate()
spark.sparkContext.setLogLevel("WARN")

raw = (
    spark.read.option("header", "true")
    .option("inferSchema", "false")
    .csv(INPUT)
)

base = raw.select(
    F.trim("transactionId").alias("transactionId"),
    F.trim("price").alias("priceRaw"),
    F.trim("quantity").alias("quantityRaw"),
    F.trim("customerRegion").alias("customerRegion"),
    F.trim("productType").alias("productType")
).withColumn("price", F.col("priceRaw").cast("double")) \
 .withColumn("quantity", F.col("quantityRaw").cast("int"))

clean = base.filter(
    F.col("transactionId").isNotNull() & (F.col("transactionId") != "") &
    F.col("price").isNotNull() & (F.col("price") > 0) &
    F.col("quantityRaw").rlike(r"^[0-9]+$") &
    F.col("quantity").isNotNull() & (F.col("quantity") > 0) &
    F.col("customerRegion").isin("North", "Central", "South", "West") &
    F.col("productType").isin(
        "Books", "Clothing", "Electronics", "Furniture",
        "Grocery", "Sports", "Stationery", "Toys"
    )
).select("transactionId", "price", "quantity", "customerRegion", "productType")

clean_count = clean.count()
print(f"Clean rows in Spark: {clean_count}")
print(f"Clean rows in Hive:  {HIVE_CLEAN_ROWS}")
if clean_count != HIVE_CLEAN_ROWS:
    raise ValueError("Hive and Spark clean-row counts do not match")

bucketed = (
    clean.withColumn(
        "bucket",
        F.pmod(F.xxhash64("transactionId"), F.lit(10))
    )
    .withColumn(
        "label",
        F.when(F.col("customerRegion") == "North", 0.0)
         .when(F.col("customerRegion") == "Central", 1.0)
         .when(F.col("customerRegion") == "South", 2.0)
         .when(F.col("customerRegion") == "West", 3.0)
    )
)

test_buckets = [9, 0]
train_source = (
    bucketed.filter(~F.col("bucket").isin(*test_buckets))
    .select("label", "price", "quantity", "productType")
    .cache()
)
test_source = (
    bucketed.filter(F.col("bucket").isin(*test_buckets))
    .select("label", "price", "quantity", "productType")
    .cache()
)

train_rows = train_source.count()
test_rows = test_source.count()
print(f"Mode: {args.mode}")
print(f"Test buckets: {test_buckets}")
print(f"Train rows: {train_rows}; test rows: {test_rows}")

indexer = StringIndexer(
    inputCol="productType", outputCol="productTypeIndex",
    handleInvalid="keep"
)
encoder = OneHotEncoder(
    inputCol="productTypeIndex", outputCol="productTypeVec",
    handleInvalid="keep"
)
numeric_assembler = VectorAssembler(
    inputCols=["price", "quantity"], outputCol="numericRaw"
)
scaler = StandardScaler(
    inputCol="numericRaw", outputCol="numericScaled",
    withMean=True, withStd=True
)
feature_assembler = VectorAssembler(
    inputCols=["numericScaled", "productTypeVec"],
    outputCol="features"
)

preprocessor = Pipeline(stages=[
    indexer, encoder, numeric_assembler, scaler, feature_assembler
])
preprocessor_model = preprocessor.fit(train_source)

train_ml = (
    preprocessor_model.transform(train_source)
    .select("label", "features").cache()
)
test_ml = (
    preprocessor_model.transform(test_source)
    .select("label", "features").cache()
)
train_ml.count()
test_ml.count()

accuracy_eval = MulticlassClassificationEvaluator(
    labelCol="label", predictionCol="prediction", metricName="accuracy"
)
f1_eval = MulticlassClassificationEvaluator(
    labelCol="label", predictionCol="prediction", metricName="f1"
)

def evaluate_model(name, model):
    predictions = model.transform(test_ml).cache()
    accuracy = accuracy_eval.evaluate(predictions)
    weighted_f1 = f1_eval.evaluate(predictions)
    print(f"\n{name}: Accuracy={accuracy:.6f}, weighted F1={weighted_f1:.6f}")
    print("Confusion matrix (rows=true label 0-3, columns=predicted label 0-3):")
    matrix = [[0 for _ in range(4)] for _ in range(4)]
    for row in predictions.groupBy("label", "prediction").count().collect():
        matrix[int(row["label"])][int(row["prediction"])] = int(row["count"])
    print("             predicted 0, 1, 2, 3")
    for i, row in enumerate(matrix):
        print(f"actual {i}: {row}")
    predictions.unpersist()
    return {"accuracy": accuracy, "f1": weighted_f1}

lr = LogisticRegression(
    featuresCol="features", labelCol="label",
    family="multinomial", maxIter=50, regParam=0.1,
    elasticNetParam=0.0, standardization=False
)

lr_times = []
lr_model = None
for run in range(1, 4):
    start = time.perf_counter()
    lr_model = lr.fit(train_ml)
    elapsed = time.perf_counter() - start
    lr_times.append(elapsed)
    print(f"LogisticRegression fit run {run}: {elapsed:.3f} seconds")

lr_metrics = evaluate_model("LogisticRegression", lr_model)

tree = DecisionTreeClassifier(
    featuresCol="features", labelCol="label",
    maxDepth=5, seed=69
)
start = time.perf_counter()
tree_model = tree.fit(train_ml)
tree_fit_time = time.perf_counter() - start
print(f"DecisionTree fit: {tree_fit_time:.3f} seconds")
tree_metrics = evaluate_model("DecisionTree", tree_model)

if lr_metrics["f1"] >= tree_metrics["f1"]:
    best_name, best_model = "LogisticRegression", lr_model
else:
    best_name, best_model = "DecisionTree", tree_model

PipelineModel(
    stages=preprocessor_model.stages + [best_model]
).write().overwrite().save(MODEL_OUT)
print(f"Best model: {best_name}; saved to {MODEL_OUT}")

result_file = f"/workspace/q3_metrics_{args.mode}.csv"
with open(result_file, "w", newline="") as f:
    writer = csv.writer(f)
    writer.writerow([
        "mode", "model", "train_rows", "test_rows", "accuracy",
        "weighted_f1", "fit_run1_sec", "fit_run2_sec",
        "fit_run3_sec", "fit_avg_sec"
    ])
    writer.writerow([
        args.mode, "LogisticRegression", train_rows, test_rows,
        lr_metrics["accuracy"], lr_metrics["f1"],
        *[round(x, 3) for x in lr_times],
        round(sum(lr_times) / len(lr_times), 3)
    ])
    writer.writerow([
        args.mode, "DecisionTree", train_rows, test_rows,
        tree_metrics["accuracy"], tree_metrics["f1"],
        round(tree_fit_time, 3), "", "", round(tree_fit_time, 3)
    ])
print(f"Metrics saved to {result_file}")

spark.stop()
