-- =====================================================================
-- 01_setup.sql: tables and the compact() function (run once)
-- Project: NYC Revenue, Budget & Payroll Analysis (PostgreSQL), Author: Rupesh Gupta
--  cleaned in Python (notebook: nyc_checkbook_financial_analysis)
-- Run order: this file --> load the clean csv files --> 02_analysis.sql --> 03_checks.sql
-- Load (psql, change the path, column order of the csv must match the table):
--   \copy payroll  FROM 'path/clean_payroll.csv'  CSV HEADER
--   \copy budget   FROM 'path/clean_budget.csv'   CSV HEADER
--   \copy revenue  FROM 'path/clean_revenue.csv'  CSV HEADER
-- DROP TABLE lines are kept off on purpose, they delete the loaded data
-- =====================================================================


-- DROP TABLE IF EXISTS payroll;   

CREATE TABLE IF NOT EXISTS payroll (
    agency VARCHAR(150),
    annual_salary NUMERIC(12,2),
    base_pay NUMERIC(12,2),
    fiscal_year SMALLINT,
    gross_pay NUMERIC(12,2),
    overtime_payments NUMERIC(12,2),
    pay_date DATE,
    title VARCHAR(150),
    pay_frequency VARCHAR(30),
    is_salaried BOOLEAN,
    is_duplicate BOOLEAN,
    is_correction BOOLEAN
);

-- DROP TABLE IF EXISTS budget; 

CREATE TABLE IF NOT EXISTS budget (
    budget_code VARCHAR(30),
    agency VARCHAR(150),
    budget_name VARCHAR(200),
    department VARCHAR(150),
    expense_category VARCHAR(150),
    adopted NUMERIC(15,2),
    modified NUMERIC(15,2),
    cash_expense NUMERIC(15,2),
    year SMALLINT
);

-- DROP TABLE IF EXISTS contract;   

CREATE TABLE IF NOT EXISTS contract (
    year SMALLINT,
    document_code TEXT,
    prime_contract_id TEXT,
    contract_class TEXT,
    prime_vendor TEXT,
    prime_contract_purpose TEXT,
    prime_contract_current_amount NUMERIC(15,2),
    prime_contract_original_amount NUMERIC(15,2),
    prime_contract_start_date DATE,
    prime_contract_end_date DATE,
    prime_contracting_agency TEXT,
    parent_contract_id TEXT,
    prime_contract_type TEXT,
    prime_contract_award_method TEXT,
    prime_contract_expense_category TEXT,
    prime_contract_apt_pin TEXT
);

-- DROP TABLE IF EXISTS revenue;   

CREATE TABLE IF NOT EXISTS revenue (
    agency VARCHAR(150),
    budget_fiscal_year SMALLINT,
    fiscal_year SMALLINT,
    revenue_category VARCHAR(150),
    adopted NUMERIC(18,2),
    recognized NUMERIC(15,2),
    revenue_class VARCHAR(100),
    modified NUMERIC(18,2),
    negative_recognized NUMERIC(15,2),
    zero_recognized NUMERIC(15,2),
    positive_recognized NUMERIC(15,2)
);


--+++++++++++++++++++++++++++++++++++++++++++++
-- generated with AI --> convert no. into k,m,b
--+++++++++++++++++++++++++++++++++++++++++++++

CREATE OR REPLACE FUNCTION compact(n NUMERIC)
RETURNS TEXT AS $$
SELECT CASE
    WHEN n IS NULL THEN NULL                                    
    WHEN ABS(n) >= 1e9 THEN ROUND(n / 1e9, 2)::text || 'B'
    WHEN ABS(n) >= 1e6 THEN ROUND(n / 1e6, 2)::text || 'M'
    WHEN ABS(n) >= 1e3 THEN ROUND(n / 1e3, 2)::text || 'K'
    ELSE ROUND(n, 2)::text
END;
$$ LANGUAGE SQL IMMUTABLE;
