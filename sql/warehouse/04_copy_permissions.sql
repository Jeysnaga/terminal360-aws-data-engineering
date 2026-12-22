GRANT USAGE ON SCHEMA gold
TO "IAMR:jeya-terminal360-warehouse-loader-role";

GRANT SELECT, INSERT, UPDATE ON TABLE
    gold.gold_monthly_movements,
    gold.gold_monthly_reported_throughput,
    gold.gold_monthly_finance,
    gold.gold_monthly_energy,
    gold.gold_monthly_occupancy
TO "IAMR:jeya-terminal360-warehouse-loader-role";

GRANT ASSUMEROLE
ON 'arn:aws:iam::418295404634:role/jeya-terminal360-redshift-role'
TO "IAMR:jeya-terminal360-warehouse-loader-role"
FOR COPY;
