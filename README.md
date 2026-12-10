# How Data Moves on AWS

A beginner-friendly data pipeline with **Amazon S3**, **AWS Glue** and **Amazon Athena**.

Built by [Nirmal Chhodvadiya](https://www.linkedin.com/in/nirmalpatel008) for the talk *How Data Moves on AWS* (SCD PPSU, 26 Nov 2026) and the hands-on workshop *Building End-to-End Data Engineering Pipelines with AWS Glue, PySpark and Amazon S3* (AWS Student Community Day 2026, Parul University, 11 Dec 2026).

![Simple flow: S3 to Glue to Athena](images/architecture-simple.png)

## The story

Our campus canteen has a billing counter that saves every order as a CSV file. The owner wants answers:

- What do students order the most?
- Which item makes the most money?
- When is rush hour?
- How many people pay with UPI vs cash?

The data is messy (just like real life): `Vada Pav`, `VADA PAV` and `  vada pav ` are all the same item, some rows are duplicates, some payment modes are blank, and some orders were cancelled.

We'll store the data in S3, clean it with Glue, and ask questions with Athena. No servers to manage.

![Demo architecture](images/architecture-demo.png)

| Step | Service | What it does here |
|---|---|---|
| 1 | Amazon S3 | Stores the raw CSV files (`raw/`) and the clean Parquet files (`processed/`) |
| 2 | Glue crawler | Looks at the CSV files and figures out the columns |
| 3 | Glue Data Catalog | Keeps the list of tables, so other services know what the data looks like |
| 4 | Glue ETL job | Cleans the data and saves it as Parquet, one folder per day |
| 5 | Amazon Athena | Lets you run SQL on files in S3, and you pay per data scanned |

## What's in this repo

```
infra/template.yaml           ONE CloudFormation stack: bucket + data, Glue, Athena, saved queries
demo.sh                       guided demo runner: up, run, down
data/generate_orders.py       makes fake canteen orders (already generated for you)
data/raw/orders/*.csv         5 days of messy orders (2,950 rows)
glue/clean_orders_job.py      the Glue ETL job (PySpark)
athena/queries.sql            all the SQL we run in the demo
scripts/setup.sh              optional shortcut: creates the bucket, IAM role and Glue database
scripts/cleanup.sh            deletes everything the console labs created
images/                       architecture diagrams
```

## Before you start

- An AWS account. New accounts get Free Tier credits that easily cover this project. Brand-new accounts can be blocked from Glue for a few days, so run the **readiness test** below first.
- Use the **Mumbai (ap-south-1)** region (top right of the console). Any region works, just stay in one.
- Expected cost: a few cents. The crawler is billed for at least 10 minutes per run and the Glue job for at least 1 minute, at about $0.44 per DPU-hour. Athena charges by data scanned, and our data is tiny. Clean up at the end.
- Nothing to install. Everything runs in the browser: the AWS console, AWS CloudShell and GitHub.

**Readiness test** (in CloudShell, region Mumbai). It should end with `Glue is ready`:

```bash
aws glue create-classifier \
  --csv-classifier '{"Name":"readiness-check","Delimiter":","}' && \
aws glue delete-classifier --name readiness-check && \
echo "Glue is ready"
```

If you see `Account ... is denied access`, open a free **Account and billing** case in AWS Support Center and ask them to enable AWS Glue for your account.

---

# Workshop path: build it yourself in the console

Two parts. First you build the pipeline by hand (labs 0 to 7), so you see every piece. Then you rebuild all of it with one command (lab 8), which is how teams do it at work.

## Lab 0: Fork, clone, set up CloudShell

1. On GitHub, click **Fork** on this repo, then **Create fork**.
2. In the AWS console (region Mumbai), open **CloudShell** (the `>_` icon in the top bar).
3. Clone **your fork** and set two helper variables:

```bash
git clone https://github.com/<your-github-username>/how-data-moves-on-aws.git
cd how-data-moves-on-aws
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
BUCKET=how-data-moves-$ACCOUNT_ID-ap-south-1
echo $BUCKET
```

Copy the bucket name it prints. If CloudShell restarts later, run the last three lines again.

## Lab 1: Amazon S3, store the raw data

1. Open **S3 > Create bucket**. Bucket name: the one `echo $BUCKET` printed. Leave everything else as default. Click **Create bucket**.
2. Open your new bucket and click **Create folder**. Name: `athena-results`. Athena will save query results here in Lab 4.
3. Upload the raw files from CloudShell:

```bash
aws s3 cp data/raw/orders/ s3://$BUCKET/raw/orders/ --recursive
```

4. In the S3 console, open your bucket, then `raw/orders/`. You'll see 5 CSV files, one per day. Open one and look at the messy item names.

## Lab 2: IAM, a role for Glue

Glue needs permission to read and write your bucket. We give it a **role**.

1. Open **IAM > Roles > Create role**.
2. Trusted entity: **AWS service**. Use case: **Glue**. Click **Next**.
3. Add these two policies: `AWSGlueServiceRole` and `AmazonS3FullAccess`. Click **Next**.
4. Role name: `GlueDemoRole`. Click **Create role**.

> `AmazonS3FullAccess` keeps the lab simple. In real projects you'd allow only your own bucket (least privilege). That's extension project 7 below.

## Lab 3: Glue Data Catalog and crawler

1. Create the database from CloudShell. (The console's **Add database** form now opens a resource-link form asking for Target Catalog and Target Database. Don't use it.)

```bash
aws glue create-database --region ap-south-1 --database-input '{"Name":"canteen_db"}'
```

2. Open **AWS Glue > Crawlers > Create crawler**. Name: `canteen-raw-crawler`. **Next**.
3. **Add a data source**: S3, path `s3://<your-bucket>/raw/orders/`. **Next**.
4. IAM role: `GlueDemoRole`. **Next**.
5. Target database: `canteen_db`. Schedule: **On demand**. **Next**, then **Create crawler**.
6. Click **Run crawler**. Wait about a minute until the status is **Completed**.
7. Open **Data Catalog > Tables > orders** and look at the columns the crawler found.

## Lab 4: Athena, see the mess

1. Open **Amazon Athena > Query editor**.
2. Set the query result location: **Settings > Manage**, enter `s3://<your-bucket>/athena-results/` (the folder from Lab 1, with the `/` at the end), **Save**.
3. On the left, pick database **canteen_db**.
4. Run the **PART A** queries from [`athena/queries.sql`](athena/queries.sql), one at a time. Query A3 shows the same item spelled 56 different ways, and A4 shows 83 blank payments, 63 cancelled orders and 51 duplicate rows.

## Lab 5: Glue ETL job, clean the data with PySpark

1. Download the script: open [`glue/clean_orders_job.py`](glue/clean_orders_job.py) in your fork and click **Download raw file**.
2. Open **AWS Glue > ETL jobs**, choose **Script editor**, engine **Spark**, then **Upload script**, pick the file, and **Create script**. (Pasting also works, but if the run fails with a SyntaxError, the editor changed some quotes while pasting: upload the file instead.)
3. Open the **Job details** tab:
   - Name: `clean-canteen-orders`
   - IAM role: `GlueDemoRole`
   - Glue version: the latest one in the list
   - Worker type: `G.1X`, Requested number of workers: `2` (smallest and cheapest)
4. Scroll to **Advanced properties > Job parameters** and add these four:

| Key | Value |
|---|---|
| `--DATABASE` | `canteen_db` |
| `--SOURCE_TABLE` | `orders` |
| `--TARGET_PATH` | `s3://<your-bucket>/processed/orders_clean/` |
| `--TARGET_TABLE` | `orders_clean` |

Type each key exactly as shown, two dashes and capitals included. If the run fails with `the following arguments are required: --SOURCE_TABLE`, one key has a typo or a space in it.

5. Click **Save**, then **Run**. Open the **Runs** tab. It takes 1 to 2 minutes and ends with **Succeeded**. (Click the run, then **Output logs**, to see its CloudWatch logs.)
6. Check S3: `processed/orders_clean/` now has folders like `order_date=2026-11-16/` with `.parquet` files inside.
7. Check the Data Catalog: there's a new table `orders_clean`. The job created it for you.

### What the job does

| Problem in raw data | Fix in the job |
|---|---|
| `VADA PAV`, `  vada pav ` | trim spaces and use Title Case: `Vada Pav` |
| Numbers stored as text | cast to int / double |
| Blank payment mode | set to `Unknown` |
| Quantity 0 (cancelled) | remove the row |
| Same order twice | remove duplicates by `order_id` |
| No total, no hour | add `total_amount`, `order_hour`, `order_date` |
| CSV is slow to query | save as Parquet, one folder per day |

## Lab 6: Athena, get the answers

Run the **PART B** queries from [`athena/queries.sql`](athena/queries.sql). With the data in this repo you should see:

- Most ordered: **Cutting Chai** (649 cups), then Vada Pav (592)
- Most money: **Cold Coffee** (Rs 17,200)
- Payments: **UPI 73.5%**, Cash 18.5%, Card 5.1%, Unknown 2.8%
- Rush hour: **1 PM**, then 11 AM and 4 PM
- 2,837 clean orders and Rs 1,25,405 in total over 5 days

Then run **PART C** and compare the **Data scanned** number for CSV vs Parquet (it's in the status line above the results, or under **Query stats**). Look at the answers too: the raw CSV says Rs 1,27,385 and the clean Parquet says Rs 1,25,405. The Rs 1,980 gap is the 51 duplicate orders counted twice in the raw data. Same question, two answers, and only the clean one is true.

## Lab 7: Clean up the console labs

In CloudShell, from the repo folder:

```bash
bash scripts/cleanup.sh
```

It deletes the Glue job, crawler, database, the `GlueDemoRole` role and your bucket (with all files).

## Lab 8: Rebuild everything with one CloudFormation stack

Everything you just clicked (bucket and data, IAM roles, Glue database, crawler, ETL job, Athena workgroup and saved queries) is in **one file**: [`infra/template.yaml`](infra/template.yaml). That's infrastructure as code.

**Use CloudShell.** It already has the AWS CLI, git and jq, and it's signed in to your account. Nothing to install. From the repo folder:

```bash
cd ~/how-data-moves-on-aws && git pull
chmod +x demo.sh  # once; or type bash demo.sh instead of ./demo.sh
./demo.sh up      # create the stack (about 2 minutes)
./demo.sh run     # guided demo: press Enter to move through each step
./demo.sh down    # delete everything, files included
```

`./demo.sh run` walks through 6 steps: raw CSV in S3, crawler, the mess in Athena, the Glue job, the 4 answers, and CSV vs Parquet scanned.

Tips:
- `AUTO=1 ./demo.sh run` runs without pausing, `FAST=1` skips the typing effect.
- If `./demo.sh` says permission denied, run `chmod +x demo.sh` or use `bash demo.sh up`.
- The stack is called `scd-canteen`, and every resource name starts with it (bucket, crawler, job, workgroup, database `scd_canteen_db`). Use `STACK=my-name ./demo.sh up` for a different name, with the same prefix on `run` and `down`.
- Prefer the console? After `./demo.sh up`, the queries are under **Athena > Saved queries** (pick the workgroup `scd-canteen` first).
- You can also create the stack from **CloudFormation > Create stack > Upload a template file**.
- The stack copies the sample data from the GitHub repo in `SourceRepoRawUrl`. To use your own data, push it to your fork and set that parameter to your fork's raw URL.
- If an earlier try of the stack failed, `./demo.sh up` shows why, deletes it, and tries again.

### Optional: run demo.sh on your own laptop

| Laptop | Install |
|---|---|
| Windows | **Git for Windows** (gives you Git Bash), **AWS CLI v2** (MSI from the AWS docs), then `winget install jqlang.jq`. Run demo.sh from **Git Bash**, not PowerShell. |
| macOS | `brew install awscli jq` |
| Linux | AWS CLI v2 installer from the AWS docs, then `sudo apt install jq git` |

Sign in once with an access key for an **IAM user** (never the root account):

```bash
aws configure --profile workshop      # paste the key, secret, region ap-south-1
export AWS_PROFILE=workshop
export AWS_REGION=ap-south-1
aws sts get-caller-identity           # should print your account ID
jq --version
```

The `export` lines last only for that terminal window. Then `./demo.sh up` from the repo folder.

---

# Extend this project (portfolio ideas)

Pick one, build it in your fork, and write about it. Each one is a resume line.

| # | Project | Level | What you'll learn |
|---|---|---|---|
| 1 | **New day, new data**: add `orders_2026-11-21.csv`, rerun the crawler and job, check the answers change | Beginner | How pipelines handle new data; Glue job bookmarks |
| 2 | **Gold table**: create a daily sales summary table with Athena `CREATE TABLE AS SELECT` (CTAS) | Beginner | Bronze, silver and gold layers (medallion architecture) |
| 3 | **Your own dataset**: swap canteen orders for IPL ball-by-ball data, college attendance, or Surat weather | Beginner | Applying the same pattern to any data |
| 4 | **Data quality rules**: add Glue Data Quality checks (quantity > 0, payment mode in a fixed list) | Intermediate | Data quality, DQDL |
| 5 | **Event-driven pipeline**: when a new CSV lands in S3, an EventBridge rule starts a Glue workflow automatically | Intermediate | Automation, EventBridge, Glue workflows and triggers |
| 6 | **Dashboard**: chart the Athena results (Amazon QuickSight, or a small Python/Streamlit app using the Athena API) | Intermediate | Analytics and visualisation |
| 7 | **Least privilege**: replace `AmazonS3FullAccess` with a policy for your bucket only, and use Lake Formation to hide `student_id` | Intermediate | IAM policies, data governance |
| 8 | **CI/CD**: a GitHub Actions workflow that validates and deploys `infra/template.yaml` on every push | Advanced | Infrastructure as code, CI/CD |

Then: add an architecture diagram to your fork's README, write a short post on LinkedIn or AWS Builder Center, and tag [Nirmal on LinkedIn](https://www.linkedin.com/in/nirmalpatel008).

## Learn more

- [Amazon S3 user guide](https://docs.aws.amazon.com/AmazonS3/latest/userguide/Welcome.html)
- [AWS Glue developer guide](https://docs.aws.amazon.com/glue/latest/dg/what-is-glue.html)
- [Amazon Athena user guide](https://docs.aws.amazon.com/athena/latest/ug/what-is.html)
- [AWS CloudFormation user guide](https://docs.aws.amazon.com/AWSCloudFormation/latest/UserGuide/Welcome.html)
- [AWS Glue pricing](https://aws.amazon.com/glue/pricing/) and [Athena pricing](https://aws.amazon.com/athena/pricing/)

## License

MIT. Use it, fork it, teach with it.
