# Operational Housekeeping & Resource Cleanup Checklist

- [x] **SQL Warehouses Stopped:** Verified `Serverless Starter Warehouse` / `wh_ecom_xs` is stopped and auto-stop is enabled.
- [x] **Schedules Disabled:** Verified `ecom_medallion_pipeline` Lakeflow Job has no active recurring schedule.
- [x] **Trial Credits Recorded:** Captured remaining credit balance in `operations/final_credits.png`.
- [x] **All Artifacts Exported:** Exported notebooks (`notebooks/`), SQL scripts (`sql/`), AI/BI dashboard JSON (`dashboards/`), Power BI `.pbix` (`powerbi/`), and Lakeflow Job JSON (`operations/job_config.json`).
- [x] **Secret & PII Audit Passed:** Confirmed `.gitignore` excludes `*.csv`, `.env`, and `*.token`; verified zero Databricks Personal Access Tokens (`dapi...`) appear in commits or screenshots.
