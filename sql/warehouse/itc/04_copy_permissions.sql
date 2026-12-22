GRANT USAGE ON SCHEMA gold
TO "IAMR:jeya-terminal360-itc-warehouse-loader-role";

GRANT SELECT, INSERT, UPDATE ON TABLE
    gold.gold_monthly_movements,
    gold.gold_monthly_reported_throughput,
    gold.gold_monthly_finance,
    gold.gold_monthly_energy,
    gold.gold_monthly_occupancy
TO "IAMR:jeya-terminal360-itc-warehouse-loader-role";

GRANT ASSUMEROLE
ON 'arn:aws:iam::743737183475:role/jeya-terminal360-itc-redshift-role'
TO "IAMR:jeya-terminal360-itc-warehouse-loader-role"
FOR COPY;
