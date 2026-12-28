-- =====================================================================
-- 02_analysis.sql: findings (PostgreSQL), run 01_setup.sql first
-- P: 0 data trap | 1 revenue | 2 budget changes | 3 payroll overtime |
--        4 overtime over time | 5 overtime v/s budget
-- Periods: revenue & budget = NYC FY2025, payroll = pay dates Jan to Dec 2025 (6 month overlap)
-- Data notes: adopted & modified repeat on every revenue row, so revenue = SUM(recognized)
--   payroll fiscal_year 2025 = Jan to Jun, 2026 = Jul to Dec (one calendar year)
--   payroll overtime = OVERTIME budget category, OVERTIME UNIFORM FORCES is not in payroll
--   payroll Is_duplicate flag (60.1% of rows) is NOT a filter, see 03_checks.sql
-- =====================================================================

--====================================================================
-- P0: THE DATA TRAP (a wrong total)
--====================================================================

--==================================
-- Total revenue by agency, top 10 (WRONG: used modified)
--==================================

SELECT agency, SUM(modified) as total_revenue
FROM revenue
GROUP BY agency 
ORDER BY total_revenue DESC
LIMIT 10;

-- ****************************************************************************************************
-- My first query summed the modified column and gave 358 trillion for one agency, which is impossible. --> Insight
-- ****************************************************************************************************

-- ---------------------------
-- Basic overview of the table
-- ---------------------------

SELECT COUNT(*) AS total_rows,
    COUNT(DISTINCT agency) AS agencies,
    MIN(modified) AS min_modified,
    MAX(modified) AS max_modified,
    SUM(modified) AS total_modified
FROM revenue;

-- *****************************************************************
-- I analyzed NYC FY2025 revenue (451,012 rows, 75 agencies) in SQL.    --> INTRO
-- *****************************************************************

-------------------------------------
-- Biggest single rows for Mayoralty
-------------------------------------

SELECT *
FROM revenue
WHERE agency = 'Mayoralty'
ORDER BY modified DESC
LIMIT 20;

-- *************************************************************************
-- I dug deep and found that adopted and modified are budget values repeated     -->INSIGHT
--     on every transaction row,so summing them overcounted by about 3,850x
--          (419.5 trillion vs the real total of 109B).
-- *************************************************************************


--====================================================================
-- P1: REVENUE, FY2025 (recognized)
--====================================================================

--==========================================
-- Total revenue by agency, top 10 (correct)
--==========================================

SELECT agency,
  SUM(recognized) AS total_revenue,
  ROUND(
   SUM(recognized) * 100 / SUM(SUM(recognized)) OVER (),1) 
      AS portion_cover,
  ROUND(
     SUM(SUM(recognized)) 
	   OVER (ORDER BY SUM(recognized) DESC) * 100/ SUM(SUM(recognized)) OVER (),1) 
			AS cumulative_pc
FROM revenue
GROUP BY agency
ORDER BY total_revenue DESC
LIMIT 10;

-- ************************************************************
-- I switched to the recognized col,which gave a total of 109B,        -->INSIGHT

-- Mayoralty is 84.2B (77.2% of citywide), top 10 agencies = 94.9%
-- ************************************************************

-------------------
--Inside Mayoralty
-------------------

SELECT revenue_category,
  revenue_class,
  SUM(recognized) AS total_revenue,
  ROUND(
     SUM(recognized) * 100 / SUM(SUM(recognized)) OVER (),1) 
	   AS pc_of_mayoralty
FROM revenue
WHERE agency = 'Mayoralty'
GROUP BY revenue_category, revenue_class
ORDER BY total_revenue DESC
LIMIT 10 ;

-- ********************************************************
-- I broke down Mayoralty and found it holds central taxes:      -->INSIGHT
--    property taxes holds (53.6%) & Income Taxes (23.7%)                   
-- ********************************************************

-------------------------------
-- Split mayoralty into 3 
-------------------------------

SELECT CASE
    WHEN agency = 'Mayoralty' AND revenue_category = 'TAXES' THEN 'Central taxes (Mayoralty)'
    WHEN agency = 'Mayoralty' THEN 'Other Mayoralty revenue'
    ELSE 'All other agencies'
  END AS revenue_source,
  SUM(recognized) AS total_revenue,
  ROUND(
     SUM(recognized) * 100 / SUM(SUM(recognized)) OVER (),1) 
	AS pc_of_citywide
FROM revenue
GROUP BY 1
ORDER BY total_revenue DESC;

-- ************************************************************************
-- Assumption: Mayoralty TAXES rows are central taxes

-- Split revenue into central taxes (73.7%), other Mayoralty revenue (3.5%)       --> INSIGHT
--              & all other agency (22.8%) of citywide 109.0B
-- ************************************************************************

----------------------------------------------
-- Without Mayoralty Taxes & Miscellaneous
----------------------------------------------

SELECT agency,
   SUM(recognized) AS total_revenue,
   ROUND(
     SUM(recognized) * 100 / SUM(SUM(recognized)) OVER (), 1) 
	AS pc_of_agency_revenue,
   ROUND(
     SUM(SUM(recognized)) 
	   OVER (ORDER BY SUM(recognized) DESC) * 100/ SUM(SUM(recognized)) OVER (), 1) 
			AS cumulative_pc
FROM revenue
WHERE NOT (agency = 'Mayoralty' AND revenue_category = 'TAXES')
  AND agency <> 'Miscellaneous'
GROUP BY agency
ORDER BY total_revenue DESC
LIMIT 10;

-- ************************************************************************************
-- Assumption: removed central taxes and the Miscellaneous bucket so agencies
--                     are compared fairly.

-- Then I ranked them by recognized revenue and used a window function to show each            --> INSIGHT
--              agency share and a running cumulative_pc                                      
-- Education leads (17.2%), top 4 = 50.2%, top 10 = 83.0% of agency revenue (~26.3B)
-- Mayoralty is still #2 (3.8B, non-tax revenue only)
-- ************************************************************************************

--------------------
-- Side by side view
--------------------

WITH revenue_total AS(

 SELECT agency,fiscal_year,
  SUM(recognized) AS total_revenue
 FROM revenue
 WHERE NOT (agency = 'Mayoralty' AND revenue_category = 'TAXES')
   AND agency <> 'Miscellaneous'
 GROUP BY agency,fiscal_year
 
),
 total_budget AS(
 SELECT agency,
  year,
  SUM(modified) AS total_budget
 FROM budget
 GROUP BY agency,year
 
)
SELECT r.agency,
   r.fiscal_year,
   compact(r.total_revenue) AS total_revenue,
   compact(b.total_budget) AS total_budget,
   compact(r.total_revenue - b.total_budget) AS revenue_budget_gap,
   ROUND((
     r.total_revenue* 100 / NULLIF(b.total_budget,0)),1)
   AS revenue_to_budget_pct
FROM total_budget b
JOIN revenue_total r
  ON b.agency = r.agency
  AND r.fiscal_year = b.year
WHERE b.agency <> 'Mayoralty'
  AND b.total_budget > 10000000
ORDER BY (r.total_revenue - b.total_budget) DESC
LIMIT 10;

-- ***********************************************************************************
-- Excluded (my choices): Mayoralty (central booking), budgets under 10M (noise)
-- Only 4 of 51 agencies recognize more revenue than their budget                          --> INSIGHT
-- Finance 2.3B v/s 360M (6.4x), Comptroller 688M v/s 126M (5.5x),
--   OATH 163M v/s 74M (2.2x), Buildings 231M vs 186M (1.24x)
-- Citywide: revenue 109B v/s budget 123.75B (88.1%)
-- ***********************************************************************************

--=================================================================================================
-- Compare Revenue vs Budget gap, which agencies bring in less revenue than their budget allocation?
--=================================================================================================

WITH budgets AS 
(
   SELECT agency,year,
    SUM(modified) AS total_budget
   FROM budget
   GROUP BY agency,year
),
 revenues AS 
 (
  SELECT agency,fiscal_year AS year,
     SUM(recognized) AS total_revenue
  FROM revenue
  WHERE NOT (agency = 'Mayoralty' AND revenue_category = 'TAXES')
    AND agency <> 'Miscellaneous'
  GROUP BY agency,fiscal_year
)
SELECT r.agency,
      r.year,
	  compact(b.total_budget) AS total_budget,
	  compact(r.total_revenue) AS total_revenue,
	  compact(r.total_revenue - b.total_budget) AS gap,
	  ROUND(
	    r.total_revenue * 100 /NULLIF(b.total_budget,0),1) 
	 AS revenue_to_budget_pct
FROM budgets b
JOIN revenues r
  ON r.agency= b.agency
  AND r.year = b.year
WHERE r.total_revenue < b.total_budget
  AND b.total_budget > 10000000
  AND b.agency NOT IN ('Mayoralty', 'Debt Service', 'Pension Contributions')
ORDER BY (r.total_revenue - b.total_budget);


-- ********************************************************************************
-- Filter: Mayoralty (central taxes), Miscellaneous, Debt Service and
--   Pension Contributions (budget buckets), budgets under 10M
-- 45 of 49 agencies recognize less revenue than their budget, only 4 are above         --> INSIGHT
-- Education -29.95B, Social Services -10.85B, Police -6.22B = 64% of the 73.1B gap
-- 20 agencies cover less than 10% of their budget, only 6 cover 50% or more
-- ********************************************************************************


--====================================================================
-- P2: BUDGET, adopted v/s modified
--====================================================================

--========================================================================
-- Agencies whose Modified budget differs significantly from Adopted budget
--========================================================================

SELECT agency,
    compact(SUM(adopted)) AS adopted_budget,
    compact(SUM(modified)) AS revised_budget,
    compact(SUM(modified) - SUM(adopted)) AS change_amt,
	ROUND(
          ((SUM(modified) - SUM(adopted)) / NULLIF(SUM(adopted), 0)) * 100, 2
      ) AS pct_of_budget_changed
FROM budget

GROUP BY agency
HAVING SUM(adopted) != 0
  AND SUM(modified) > 10000000
  AND ABS((SUM(modified) - SUM(adopted))* 100 / NULLIF(SUM(adopted),0)) >= 10
ORDER BY ABS(SUM(modified) - SUM(adopted)) DESC;

-----------------------
-- filter budget bucket
-----------------------

SELECT agency,
    compact(SUM(adopted)) AS adopted_budget,
    compact(SUM(modified)) AS revised_budget,
    compact(SUM(modified) - SUM(adopted)) AS change_amt,
	ROUND(
          ((SUM(modified) - SUM(adopted)) / NULLIF(SUM(adopted), 0)) * 100, 2
      ) AS pct_of_budget_changed
FROM budget

WHERE NOT agency = 'Debt Service'
  AND agency <> 'Miscellaneous'
GROUP BY agency
HAVING SUM(adopted) != 0
  AND SUM(modified) > 10000000
  AND ABS((SUM(modified) - SUM(adopted))* 100 / NULLIF(SUM(adopted),0)) >= 10
ORDER BY ABS(SUM(modified) - SUM(adopted)) DESC;


--====================================================================
-- P3: PAYROLL OVERTIME, calendar 2025
--====================================================================

--======================================
--Overtime as % of total pay per agency
--=====================================

SELECT agency,
    SUM(gross_pay) AS total_pay,
    SUM(overtime_payments) AS total_overtime,
    ROUND(
	  SUM(overtime_payments) * 100 / NULLIF(SUM(gross_pay),0),2)
	AS overtime_percent,
    ROUND(
      SUM(overtime_payments)*100 / SUM(SUM(overtime_payments)) OVER (),1)
	 AS share_of_ot_pct
FROM payroll
GROUP BY agency
ORDER BY total_overtime DESC
LIMIT 10;

--------------------------------------------------------
-- Percent, dollars and over-representation, full table
--------------------------------------------------------

SELECT agency,
   SUM(gross_pay) AS total_pay,
   SUM(overtime_payments) AS total_overtime,
   ROUND(
     SUM(overtime_payments)*100 / NULLIF(SUM(gross_pay),0),2)
	AS overtime_percent,
   ROUND(
     SUM(overtime_payments)*100 / SUM(SUM(overtime_payments)) OVER (),1)
	AS share_of_ot_pct,
   ROUND(
     SUM(gross_pay)*100 / SUM(SUM(gross_pay)) OVER (),1) 
	AS share_of_pay_pct
FROM payroll
GROUP BY agency
ORDER BY total_overtime DESC
LIMIT 10;

-- *********************************************************************************************      
-- Police = biggest overtime bill (145.6M) but fair share (17.9% of OT v/s 18.1% of pay)
-- Transportation = 13.3% of OT with only 2.0% of pay (15.51% rate), about 6x its fair share        --> INSIGHT
-- Education = 44.7% of pay but 5.2% of OT, so the citywide rate without Education is about 4.1%
-- Top 10 agencies = 83.8% of all overtime dollars                 
-- *********************************************************************************************

--=====================================================================================
--Calculate overtime as % of gross pay per agency, then rank agencies by that %
--=====================================================================================

WITH gp AS (
  SELECT agency,
    SUM(gross_pay)AS total_pay,
    SUM(overtime_payments) AS overtime_pay,
    SUM(overtime_payments)* 100 / NULLIF(SUM(gross_pay),0) AS overtime_raw
  FROM payroll
  GROUP BY agency
)
SELECT agency,
    compact(total_pay) AS total_pay,
    compact(overtime_pay) AS overtime_pay,
    ROUND(overtime_raw,1) AS overtime_pc,
    RANK() OVER (ORDER BY overtime_raw DESC) AS ranks
FROM gp
ORDER BY overtime_raw DESC
LIMIT 10;

-- *****************************************************************************************
-- Probation and Campaign Finance both show 5.3, ranks 8 and 9 come from raw values
-- Top 10 by rate = 11.7% of city pay but 49.3% of city overtime dollars                       --> INSIGHT
-- Transportation 15.5, Citywide Admin Services 14.7, Homeless Services 12.5, Elections 12.1
-- Police and Fire rate = plain OVERTIME only, OVERTIME UNIFORM FORCES is not in payroll
-- *****************************************************************************************

--========================================================
-- Rank agencies by total overtime (RANK() or DENSE_RANK())
--========================================================

SELECT agency,
  SUM(overtime_payments
       ) AS total_ot,  
  round((SUM(overtime_payments) / NULLIF(SUM(gross_pay),0)) * 100, 2
          ) AS overtime_weight_in_pay,	  
  RANK () OVER (ORDER BY SUM(overtime_payments) DESC
                 ) AS Rank,
  DENSE_RANK () OVER (
                      ORDER BY SUM(overtime_payments) / NULLIF(SUM(gross_pay), 0) * 100 DESC 
                                    ) AS real_pay_weight_ranking
FROM payroll
GROUP BY agency
HAVING SUM(overtime_payments) != 0;

-- *******************************************************************************************
-- Pool: 54 agencies with overtime (HAVING total overtime != 0), ranks are among these
-- Only 5 agencies are top 10 on both: Transportation, Social Services,
--   Environmental Protection, Children's Services, Citywide Admin Services
--   They hold 9% of pay but 41.1% of overtime dollars                                        --> INSIGHT
-- Police, Fire, Education, Correction, Sanitation: top 10 in dollars only
--   (77% of pay, 42.7% of overtime)
-- Homeless Services, Elections, Probation, Campaign Finance, Parks: top 10 in rate only
-- Rate rank uses the unrounded ratio, so no false ties
-- Police, Fire, Sanitation: payroll has plain OVERTIME only, uniformed forces overtime (1.92B) sits outside it
-- *******************************************************************************************

--==========================================================================
--Agencies whose overtime spend is above the overall average overtime spend
--==========================================================================

WITH agency_ot AS (

  SELECT agency,
    SUM(overtime_payments) AS total_ot
  FROM payroll
  GROUP BY agency
)

SELECT agency,
    compact(total_ot) AS total_ot_short,
    compact((SELECT AVG(total_ot) FROM agency_ot)) AS avg_agency_ot,
	ROUND(
	 total_ot / (SELECT AVG(total_ot) FROM agency_ot),1)
	as times_more_than_avg
FROM agency_ot
WHERE total_ot > (SELECT AVG(total_ot) FROM agency_ot)
ORDER BY total_ot DESC;

--================================================================================================
--A view of salaried-only payroll summary (Is_salaried = true), per paycheck not per employee
--================================================================================================

-------------------------
-- What is in is_salaried
-------------------------

SELECT is_salaried,
    COUNT(*) AS pay_rows,
    compact(SUM(gross_pay)) AS total_pay,
    compact(SUM(overtime_payments)) AS total_overtime
FROM payroll
GROUP BY is_salaried;

-----------------------------------------------------------------------
-- Which big ot agencies lose the most when you keep only salaried rows
-----------------------------------------------------------------------

SELECT agency,

    COUNT(*) AS pay_rows,
    ROUND(
	  COUNT(*) FILTER (
	   WHERE is_salaried) * 100 / COUNT(*),1) 
	AS pct_rows_salaried,
    ROUND(
	  SUM(gross_pay) FILTER (
	   WHERE is_salaried) * 100 / NULLIF(SUM(gross_pay),0),1) 
	AS pct_pay_salaried,
    ROUND(
	  SUM(overtime_payments) FILTER (
	    WHERE is_salaried) * 100/ NULLIF(SUM(overtime_payments),0),1) 
	AS pct_ot_salaried
	
FROM payroll
GROUP BY agency
HAVING SUM(overtime_payments) > 10000000
ORDER BY SUM(overtime_payments) DESC;

-----------------------
-- Creating views table
-----------------------

DROP VIEW IF EXISTS s_p_summary;

CREATE VIEW s_p_summary AS

 SELECT agency,
    COUNT(*) AS paycheck_rows,
    ROUND(
    AVG(annual_salary),1) AS avg_salary_per_paycheck,
    SUM(gross_pay) AS total_pay,
    SUM(overtime_payments) AS total_overtime
 FROM payroll
 WHERE is_salaried = true
 GROUP BY agency;

 SELECT * FROM s_p_summary LIMIT 5;

 -- ************************************************************
-- Salaried rows: 74.5% of rows, 89% of pay, but only 71.8% of overtime           --> INSIGHT
-- Overtime rate: salaried 1.91% vs not salaried 6.09% (about 3.2x)
-- The filter drops 28.2% of citywide overtime
-- avg_salary_per_paycheck is weighted by paychecks, not an average per employee
-- ************************************************************


--====================================================================
-- p 4: OVERTIME OVER TIME (pay month)
--====================================================================

--===============================================
-- Monthly overtime trend for Board of Elections
--===============================================

------------------------------
-- Exact date range of each FY
------------------------------

SELECT fiscal_year, MIN(pay_date) AS first_pay_date, MAX(pay_date) AS last_pay_date
FROM payroll
GROUP BY fiscal_year
ORDER BY fiscal_year;

---------------------------------------
-- Board of Elections monthly overtime
---------------------------------------

SELECT DATE_TRUNC('month', pay_date)::date AS pay_month,
   SUM(overtime_payments) AS total_ot,
   ROUND(
     SUM(overtime_payments)*100/ SUM(SUM(overtime_payments)) OVER (),1)
	AS share_of_ot_pct
FROM payroll
WHERE agency = 'Board of Elections'
GROUP BY DATE_TRUNC('month', pay_date)
ORDER BY pay_month;                                                                

---------------------------------
-- Total overtime_payment --> BOD
---------------------------------

SELECT SUM(overtime_payments) AS total_ot
FROM payroll
WHERE agency = 'Board of Elections';

-- ******************************************************************************
-- BOD, calendar 2025: total overtime = 14.77M
-- July (3.30M, 22.3%) + November (3.23M, 21.9%) = 44.2% of the year                 --> INSIGHT
-- Peak months are about 2.6x to 2.7x the average month, and 18x the lowest (Feb)
-- Overtime builds up in June and October before each peak
-- Consistent with the election calendar (hypothesis)
-- ******************************************************************************

--==============================================================
--Running total of monthly overtime spend across calendar 2025
--==============================================================

SELECT DATE_TRUNC('month', pay_date)::date AS pay_month,
   fiscal_year,
   compact(SUM(overtime_payments)) AS monthly_ot,
   compact(ROUND(
     SUM(SUM(overtime_payments)) OVER () / 12, 1))
   AS monthly_ot_avg,
   compact(SUM(SUM(overtime_payments)) OVER (
    ORDER BY DATE_TRUNC('month', pay_date)
    ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
   )) AS running_total,
     ROUND(
   SUM(SUM(overtime_payments)) OVER (
    ORDER BY DATE_TRUNC('month', pay_date)
    ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
   ) * 100 / SUM(SUM(overtime_payments)) OVER (),1)
  AS cumulative_pct
FROM payroll
GROUP BY DATE_TRUNC('month', pay_date), fiscal_year
ORDER BY pay_month;

-- *********************************************************************************
-- Monthly overtime and running total by pay month, calendar 2025 (Jan to Dec)
-- FY switches 2025 to 2026 in July (one calendar year, 12 months)
-- Total 813.29M, about 49% paid by the end of June, 92% by the end of November           --> INSIGHT
-- Overtime is steady: average month 67.8M, no big seasonal swing 
-- Only January (81.3M) and August (94.0M) are well above average, cause not checked
-- *********************************************************************************

--============================================================
--Month with highest citywide overtime, confirm August finding
--============================================================

SELECT
    EXTRACT(MONTH FROM pay_date) AS month,
    compact(SUM(overtime_payments)) AS ot_pay,
    ROUND(SUM(overtime_payments) * 100.0 / SUM(SUM(overtime_payments)) OVER (), 1) AS pct_of_year,
    RANK () OVER( ORDER BY SUM(overtime_payments) DESC ) AS ot_rank
FROM  payroll
GROUP BY month
ORDER BY SUM(overtime_payments) DESC;

-- *****************************************************************************
-- August is #1: 93.97M, 11.6% of the year (813.29M), January is #2 (81.28M, 10.0%)    --> INSIGHT
-- August is 43.7% above the average of the other 11 months
-- Gross pay also peaks in August (3.75B), overtime stays about 2.5% of pay, so it is payroll-wide
-- *****************************************************************************

--=============================================================
--Month-over-month change in overtime spend per agency (LAG())
--=============================================================

WITH m AS (

 SELECT agency, 
    EXTRACT(MONTH FROM pay_date) AS month,
    SUM(overtime_payments) AS ot
 FROM payroll
 GROUP BY agency, month
 
),

d AS (
 SELECT agency, month, ot,
    ot - LAG(ot) OVER (
	 pITION BY agency ORDER BY month)
  AS change
 FROM m
 
)

SELECT agency, month, 
    compact(ot) AS monthly_ot, 
	compact(change) AS months_change
FROM d
WHERE change IS NOT NULL
ORDER BY ABS(change) DESC
LIMIT 10;

-------------------------------------
-- Is aug and jan have an extra pay ?
-------------------------------------

SELECT DATE_TRUNC('month', pay_date)::date AS pay_month,
       COUNT(DISTINCT pay_date) AS pay_dates,
       COUNT(*) AS pay_rows,
       compact(SUM(gross_pay)) AS monthly_pay,
       compact(SUM(overtime_payments)) AS monthly_ot
FROM payroll
GROUP BY DATE_TRUNC('month', pay_date)
ORDER BY pay_month;

-- **********************************************************************************************
-- Top 10 month-over-month overtime 
-- 7 of 10 are August & September: 4 August rises (+18.12M) and 3 September drops (-15.56M)      --> INSIGHT
-- Transportation +7.20M in August (8.10M to 15.30M, about +89%), then -6.44M in September
-- Transportation, Fire, Police and Social Services = 65.5% of the citywide August jump (+27.66M)
-- Police hold 3,4,6,8 of the 10 rows (Feb, Aug, Sep, Oct)
-- Ranked by dollars, so big agencies lead. Gross pay also rises in August, so it is payroll-wide
-- 11 to 15 distinct pay dates per month, August has the fewest (11) but the highest pay
-- **********************************************************************************************


--====================================================================
-- P 5: OVERTIME v/s BUDGET
--====================================================================

--==================================================================
-- Budgeted v/s actual overtime by agency (budget table only,FY2025)
--==================================================================

WITH overtime_budget AS (

 SELECT agency,
  SUM(modified) AS budgeted_ot,
  SUM(cash_expense) AS spent_ot
 FROM budget
 WHERE expense_category ILIKE '%overtime%'
 GROUP BY agency
 
)

 SELECT agency,
   compact(budgeted_ot) AS budgeted_ot,
   compact(spent_ot) AS spent_ot,
   compact(spent_ot - budgeted_ot) AS overspend,
   ROUND(
     spent_ot* 100 / NULLIF(budgeted_ot,0),1)
   AS pct_of_budget_spent,
   compact(SUM(spent_ot - budgeted_ot) OVER (
     ORDER BY (spent_ot - budgeted_ot) DESC
     ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)) AS running_overspend
 FROM overtime_budget
 ORDER BY (spent_ot - budgeted_ot) DESC
 LIMIT 10;
 
-- ***************************************************************************************
-- Top 10 agencies spent 150.7M more on overtime than planned                          
-- Transportation is the biggest: planned 62.5M, spent 99.5M (+36.9M,159%)
-- Transportation + Social Services + Education = 91.1M, about 60% of the top 10 overspend   --> INSIGHT
-- Assumption: cash_expense = actual spending, PY OVERTIME lines included
-- ***************************************************************************************

----------------------------------
-- Which overtime categories exist
----------------------------------

SELECT expense_category,
    COUNT(*) AS budget_lines,
    compact(SUM(modified)) AS planned,
    compact(SUM(cash_expense)) AS spent
FROM budget
WHERE expense_category ILIKE '%overtime%'
GROUP BY expense_category
ORDER BY SUM(modified) DESC;

-- ********************************************************************************
-- OVERTIME UNIFORM FORCES 1.98B planned, 1.92B spent. OVERTIME 613.82M planned, 787.69M spent (128%)
-- PY OVERTIME lines are tiny (under 4M)                                       --> INSIGHT
-- ********************************************************************************

--------------------------------------------------------------------
-- Does payroll match the plain OVERTIME category, agency by agency?
--------------------------------------------------------------------

SELECT p.agency,
   compact(p.ot_pay) AS payroll_ot,
   compact(b.spent_ot) AS budget_overtime_spent,
   ROUND(
     p.ot_pay * 100 / NULLIF(b.spent_ot,0),1) AS payroll_pct_of_spent
FROM (
  SELECT agency, SUM(overtime_payments) AS ot_pay
      FROM payroll
      GROUP BY agency) p
JOIN (
   SELECT agency, SUM(cash_expense) AS spent_ot
      FROM budget
      WHERE expense_category = 'OVERTIME'
      GROUP BY agency) b
  ON p.agency = b.agency
WHERE p.ot_pay != 0
ORDER BY b.spent_ot DESC
LIMIT 15;

-- ***************************************************************************************
-- Payroll overtime v/s budget overtime spent (OVERTIME category only)
-- The 15 largest agencies align (91.9% to 111.4%), 103.4% together                 --> INSIGHT
-- Police 100.4%, Fire 103.8%, Correction 104.4%, Sanitation 111.4%
-- Payroll total (813.3M) = 103.3% of OVERTIME spending (787.7M)
-- OVERTIME UNIFORM FORCES (1.92B spent, 4 agencies) does not show up in payroll overtime
-- Payroll = calendar 2025, budget = FY2025, so only 6 months overlap. Cause inside payroll not verified
-- ***************************************************************************************

---------------------------------------------------------
-- Uniformed forces overtime by agency, planned vs spent
---------------------------------------------------------

SELECT agency,
    compact(SUM(modified)) AS planned,
    compact(SUM(cash_expense)) AS spent,
    compact(SUM(cash_expense) - SUM(modified)) AS underspend,
    ROUND(
	 SUM(cash_expense) * 100 /NULLIF(SUM(modified),0),1)
	AS pct_spent,
	compact(SUM(SUM(modified)) OVER () ) AS total_planned ,
	compact(SUM(SUM(cash_expense)) OVER () ) AS total_spend
FROM budget
WHERE expense_category = 'OVERTIME UNIFORM FORCES'
GROUP BY agency
HAVING SUM(modified) > 0
ORDER BY SUM(cash_expense) DESC;

-- *********************************************************************************
-- Only 4 agencies, total spent is 1.92B (97.3% of the 1.98B revised plan)          
-- Police 959.75M (95.7%, -43.6M), Fire 478.09M (98.4%, -7.9M),
--    Correction 306.95M (98.1%, -6.0M),Sanitation 177.98M (102.9%, +5.1M),             --> INSIGHT
-- Police and Fire = 75% of uniformed overtime spending
-- Note: modified is the revised budget, so a close match may reflect plan revisions
-- *********************************************************************************

--====================================================================
-- Which agencies exceed their overtime budget, and by what percentage?
--====================================================================

SELECT p.agency,
   SUM(p.overtime_payments) AS ot_pay,
   b.budgeted_ot,
   SUM(p.overtime_payments) - b.budgeted_ot AS overspend_amt,
   ROUND((
     (SUM(p.overtime_payments) - b.budgeted_ot) / NULLIF(b.budgeted_ot, 0)) * 100, 2)
	    AS pc_over_budget
FROM payroll p
JOIN (
  SELECT agency,
    SUM(modified) AS budgeted_ot
  FROM budget
  WHERE expense_category = 'OVERTIME'
  GROUP BY agency
) b 

ON p.agency = b.agency
GROUP BY p.agency, b.budgeted_ot
HAVING SUM(p.overtime_payments) > b.budgeted_ot
   AND b.budgeted_ot >= 1000000
ORDER BY pc_over_budget DESC;

-- ***************************************************************************************
-- Payroll overtime v/s OVERTIME budget (modified), budget >= 1M (my choice), 21 agencies are over
-- Total overspend about 192.8M, Transportation +46.17M (+74.6%), Social Services +32.49M (+75.5%),
--    Education +24.25M (+136.1%) = 53% of it                                       --> INSIGHT
-- Police +3.8%, Fire +7.7% look small because OVERTIME UNIFORM FORCES is not in this category
-- pc_over_budget = (payroll - budget) / budget, so 74.6% means payroll is 174.6% of the budget
-- ***************************************************************************************

--======================================================
-- Which agencies use less than 50% of budgeted overtime?
--======================================================

SELECT agency,
    compact(SUM(modified)) AS budgeted_ot,
    compact(SUM(cash_expense)) AS spent_ot,
    ROUND(
	  SUM(cash_expense) * 100 / NULLIF(SUM(modified),0),1) 
	AS pct_used
FROM budget
WHERE expense_category = 'OVERTIME'
GROUP BY agency
HAVING SUM(modified) >= 100000
   AND SUM(cash_expense) * 100 / NULLIF(SUM(modified), 0) < 50
ORDER BY pct_used DESC;

-- ***************************************************************************************
-- Agencies using less than 50% of budgeted overtime (OVERTIME only, filter budget >= 100K)
-- Only 2 qualify, both small: Actuary 22.3% used, Payroll Administration 10.4% used                        --> INSIGHT
-- Combined budget 218.37K, spent 34.63K (15.9% used), 183.74K unused
-- Tiny next to Police alone (145.62M overtime), so not a material saving
-- Uniformed forces are missing because this query matches 'OVERTIME' exactly (they spent 95.7% to 102.9% of plan, see above)
-- ***************************************************************************************

--===================================================================
-- A view combining Payroll + Budget for overtime alignment, reusable
--===================================================================

DROP VIEW IF EXISTS join_pay_budget ;

CREATE VIEW join_pay_budget AS (

 WITH pay_join AS (
    SELECT agency,
	  SUM(gross_pay) AS total_pay,
	  SUM(overtime_payments) AS ot_pay
	FROM payroll
	GROUP BY agency
 ),
 budget_join AS (
    SELECT agency,
	  SUM(modified) FILTER (WHERE expense_category = 'OVERTIME') AS budget_ot,
	  SUM(cash_expense) FILTER (WHERE expense_category = 'OVERTIME') AS spent_ot,
	  SUM(cash_expense) FILTER (WHERE expense_category = 'OVERTIME UNIFORM FORCES') AS spent_uniformed_ot
	FROM budget
	GROUP BY agency
 )
SELECT p.agency,
      p.total_pay,
	  p.ot_pay,
	  b.budget_ot,
	  b.spent_ot,
	  b.spent_uniformed_ot,
	  ROUND(
	    p.ot_pay * 100/ NULLIF(b.spent_ot, 0),1)
	 AS payroll_pct_of_spent_ot
FROM pay_join p
JOIN budget_join b
  ON p.agency = b.agency
WHERE p.ot_pay != 0
  AND b.spent_ot IS NOT NULL
);

-----------------
-- Checking join
-----------------

SELECT agency,
   compact(ot_pay) AS payroll_ot,
   compact(spent_ot) AS budget_ot_spent,
   payroll_pct_of_spent_ot 
FROM join_pay_budget
ORDER BY spent_ot DESC
LIMIT 10;
