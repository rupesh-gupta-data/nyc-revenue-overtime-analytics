# NYC Money Story: Revenue, Budget and Overtime Analytics

Where does NYC revenue come from, and where does overtime go?

![Dashboard](images/nyc_dashboard.png)

## Tools
Python (pandas), PostgreSQL, Power BI

## Data
NYC Checkbook style tables.
- Revenue: 451,012 clean rows (FY2025)
- Budget: 192,314 clean rows (FY2025)
- Payroll: 10.1M rows (Jan to Dec 2025)

## Key findings
- Revenue is $109.0B. 73.7% is central taxes booked under Mayoralty.
- Property tax is $45.1B (41% of revenue).
- 16 of 132 agencies hold 95.7% of $813.3M payroll overtime.
- August overtime rose 44%, and gross pay rose 39%.

## A data trap I fixed
Budget columns repeat on every revenue row. Summing them
overcounted by about 3,850x.

## Limits
- 63.4% of revenue rows were removed as exact duplicates. There is no ID column.
- Payroll (calendar 2025) and revenue/budget (FY2025) overlap by only 6 months.
- Reasons for the August spike are not verified.

## Files
- python/ : data cleaning
- sql/ : setup, analysis, checks, Power BI views
- powerbi/ : one-page report
- images/ : nyc-dashboard screenshot
