CREATE USER "IAMR:jeya-terminal360-itc-warehouse-loader-role"
PASSWORD DISABLE NOCREATEDB NOCREATEUSER;

GRANT USAGE ON SCHEMA gold
TO "IAMR:jeya-terminal360-itc-warehouse-loader-role";

GRANT SELECT, INSERT, DELETE ON TABLE
    gold.gold_monthly_movements,
    gold.gold_monthly_reported_throughput,
    gold.gold_monthly_finance,
    gold.gold_monthly_energy,
    gold.gold_monthly_occupancy
TO "IAMR:jeya-terminal360-itc-warehouse-loader-role";

REVOKE ASSUMEROLE ON ALL FROM PUBLIC FOR ALL;

GRANT ASSUMEROLE
ON 'arn:aws:iam::743737183475:role/jeya-terminal360-itc-redshift-role'
TO "IAMR:jeya-terminal360-itc-warehouse-loader-role"
FOR COPY;
