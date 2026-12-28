-- =====================================================================
-- 03_checks.sql: validation and known data issues (support for 02_analysis.sql)
-- =====================================================================

--====================================================================
-- CHECKS: table previews and shape
--====================================================================

SELECT * FROM payroll 
LIMIT 10;

SELECT * FROM budget
LIMIT 10;

SELECT * FROM revenue
LIMIT 10;

---------------------
-- Shape of the table
---------------------

SELECT COUNT(*) AS total_rows,
    COUNT(DISTINCT agency) AS agencies,
    SUM(gross_pay) AS total_gross_pay,
	MAX(gross_pay) AS max_gross_pay,
	MIN(gross_pay) AS min_gross_pay,
    SUM(overtime_payments) AS total_overtime
FROM payroll;

--========================================================================
--Budget joined with Revenue by agency and fiscal year, side by side view
--========================================================================

SELECT (SELECT compact(SUM(recognized)) FROM revenue) AS total_revenue,
       (SELECT compact(SUM(modified)) FROM budget) AS total_budget;

----------------------------------------------
-- 2. Revenue agencies with no match in budget
---------------------------------------------- 

SELECT DISTINCT r.agency
FROM revenue r
LEFT JOIN budget b ON r.agency = b.agency
WHERE b.agency IS NULL;

--------------------------------------
-- Counting Distinct agency in payroll
--------------------------------------

SELECT COUNT(DISTINCT(agency))
FROM payroll;

-- *********************************************************************************
-- Agencies above the average overtime spend (average = 6.16M per agency)
-- Pool: all 132 agencies, only 54 have any overtime
-- 16 agencies (12%) are above it and hold 778.40M, 95.7% of all overtime (813.29M)   --> INSIGHT
-- Police 145.62M (23.6x avg), Transportation 108.06M (17.5x), Fire 94.89M (15.4x)
-- Top 3 = 42.9% of all overtime, top 5 = 59.8%, 5 agencies are above 10x the average
-- Police, Fire, Correction and Sanitation (uniformed) = 305.08M, 37.5% of all overtime
-- Dollars follow size: Education is 6.8x the average, but only 0.27% of its pay is overtime
-- *********************************************************************************

------------------------------------------
-- How many agencies passed the 10M filter
------------------------------------------

SELECT COUNT(*) AS agencies_over_10m
FROM (SELECT agency FROM budget
      GROUP BY agency
      HAVING SUM(modified) > 10000000) t;
	  
-- ***************************************************************************************
-- Significant = 10% or more change (my choice). Filters: revised budget above 10M, adopted not zero
-- 24 of 56 agencies pass: 21 raised, 3 cut                                                         --> INSIGHT
-- Debt Service (+3.34B, +91%) and Miscellaneous (-2.15B) are budget buckets, not agencies
-- Real agencies: Social Services(DSS) +1.62B, ACS +1.25B, Police +1.08B 
--                   (about 65% of the 6.06B raised)
-- Real agencies, percent: Elections +96.1%, ACS +44.8%, Campaign Finance Board +44.0%
-- Largest cut: Emergency Management -43.0% (198.64M to 113.23M)
-- 2nd query (without the 2 buckets) = 22 agencies
-- ***************************************************************************************

--====================================================================
-- KNOWN DATA ISSUES (from the Python cleaning)
--====================================================================

--=====================================================================
-- Check: duplicate & correction flags in payroll (do NOT filter them out)
--=====================================================================

SELECT is_duplicate, is_correction,
    COUNT(*) AS pay_rows,
    compact(SUM(gross_pay)) AS total_pay,
    compact(SUM(overtime_payments)) AS total_overtime
FROM payroll
GROUP BY is_duplicate, is_correction
ORDER BY is_duplicate, is_correction;

-- ************************************************************
-- Python flagged 6,069,287 rows (60.1%) as is_duplicate and 40,717 rows (0.4%) as is_correction   --> INSIGHT
-- is_duplicate marks every copy (the first one too) and payroll has no employee ID, so these are
--   mostly different employees with the same title & pay, not true duplicates
-- Payroll overtime matches the budget OVERTIME spending within 3% without removing them
-- So no WHERE is_duplicate filter in the payroll queries. Corrections stay in (real negative adjustments)
-- [confirm the counts with the query above]
-- ************************************************************

--==========================================
-- Gross v/s net recognized revenue
--==========================================

SELECT compact(SUM(CASE WHEN recognized > 0 THEN recognized END)) AS positives,
       compact(SUM(CASE WHEN recognized < 0 THEN recognized END)) AS negatives,
       compact(SUM(recognized)) AS net_total
FROM revenue;

-- ************************************************************
-- Positives 190.34B, negatives -81.34B, net 109.00B
-- Offsetting +/- entries exist (4 exact pairs, 8 rows, removed in Python), the rest stay in
-- They cancel out, so net revenue is unchanged, only gross positives are inflated
-- ************************************************************

-------------------------------------------------------------------------
-- Overtime above 65,504 (the float16 maximum used in Python)
-------------------------------------------------------------------------

SELECT agency, pay_date, base_pay, gross_pay, overtime_payments
FROM payroll
WHERE overtime_payments > 65504
ORDER BY overtime_payments DESC;

-- ************************************************************
-- Python cast Overtime Payments to float16 (max 65,504), 2 rows overflowed to inf
--   (both Department of Environmental Protection) and were replaced with gross pay - base pay
-- Expected: 2 rows, 78,652.75 + 89,396.46 = 168,049.21, about 0.02% of the 813.29M total   --> CHECK
-- Gross pay also holds other pay, so these 2 values are upper bounds. Effect on totals is tiny
-- [verify the 2 rows after running]
-- ************************************************************

-------------------------------------------------------------------------
-- Known limits of the Python cleaning (nothing to run)
-------------------------------------------------------------------------

-- Revenue: 781,826 exact duplicate rows (63.4%) were removed, there is no ID column,
--   so some may have been real repeated lines. Raw total was not compared with the clean total
-- Payroll: Is_duplicate uses keep=False (flags every copy, 60.1% of rows), not used as a filter
-- Payroll: is_correction (0.4% of rows) stays in, they are real negative adjustments
-- Money columns: Overtime Payments went through float16, Check Amount (spending) through float32
