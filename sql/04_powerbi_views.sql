CREATE OR REPLACE VIEW v_payroll_month AS
SELECT REPLACE(agency,'Board # ','Board #') AS agency,
       DATE_TRUNC('month', pay_date)::date AS pay_month,
       is_salaried,
       COUNT(*) AS pay_rows,
       COUNT(*) FILTER (WHERE overtime_payments > 0) AS rows_with_ot,
       SUM(gross_pay) AS gross_pay,
       SUM(overtime_payments) AS overtime
FROM payroll
GROUP BY 1,2,3;

CREATE OR REPLACE VIEW v_revenue AS
SELECT REPLACE(agency,'Board # ','Board #') AS agency, revenue_category, revenue_class,
       CASE WHEN agency='Mayoralty' AND revenue_category='TAXES' THEN 'Central taxes'
            WHEN agency='Mayoralty' THEN 'Other Mayoralty'
            ELSE 'Agencies' END AS revenue_group,
       SUM(recognized) AS recognized
FROM revenue
GROUP BY 1,2,3,4;

CREATE OR REPLACE VIEW v_budget AS
SELECT agency, expense_category,
       SUM(adopted) AS adopted, SUM(modified) AS modified, SUM(cash_expense) AS cash_expense
FROM budget
GROUP BY 1,2;

CREATE OR REPLACE VIEW v_agency AS
SELECT agency FROM v_revenue UNION SELECT agency FROM v_payroll_month UNION SELECT agency FROM v_budget;