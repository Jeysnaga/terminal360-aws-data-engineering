GRANT UPDATE ON TABLE
    gold.gold_monthly_movements,
    gold.gold_monthly_reported_throughput,
    gold.gold_monthly_finance,
    gold.gold_monthly_energy,
    gold.gold_monthly_occupancy
TO "IAMR:jeya-terminal360-itc-warehouse-loader-role";

REVOKE DELETE ON TABLE
    gold.gold_monthly_movements,
    gold.gold_monthly_reported_throughput,
    gold.gold_monthly_finance,
    gold.gold_monthly_energy,
    gold.gold_monthly_occupancy
FROM "IAMR:jeya-terminal360-itc-warehouse-loader-role";

GRANT TEMP ON DATABASE terminal360_dw
TO "IAMR:jeya-terminal360-itc-warehouse-loader-role";
