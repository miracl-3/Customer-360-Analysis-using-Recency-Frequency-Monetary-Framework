/* =========================================================
   RFM Analysis Project
   Purpose:
   - Explore customer and transaction data
   - Build cleaned customer-level transaction base
   - Compute normalized RFM metrics
   - Assign quartile-based RFM scores
   - Map customers into business-friendly segments
   - Produce descriptive outputs for Power BI
   ========================================================= */

SET NOCOUNT ON;

/* =========================================================
   0. Clean up
   ========================================================= */

DROP TABLE IF EXISTS dbo.customer_mapping;
DROP TABLE IF EXISTS dbo.customer_rfm_score;
DROP TABLE IF EXISTS dbo.customer_rfm;

DECLARE @report_date date = '2022-09-01';

/* =========================================================
   1. Data Exploration & Filtering
   ========================================================= */

-- Preview source table
SELECT *
FROM dbo.customer_registered;

-- Check number of overlapped users data - distinct id first
SELECT COUNT(DISTINCT id) AS distinct_users
FROM dbo.customer_registered;

-- Compare with total rows
SELECT COUNT(*) AS total_rows
FROM dbo.customer_registered;

-- Each user has 1 contract only
SELECT 
    id AS user_id,
    COUNT(contract) AS number_of_contracts
FROM dbo.customer_registered
GROUP BY id
ORDER BY number_of_contracts ASC;

-- Each contract may have more than 1 user
SELECT 
    contract,
    COUNT(id) AS number_of_users
FROM dbo.customer_registered
GROUP BY contract
ORDER BY number_of_users DESC;

/* =========================================================
   2. Build customer_rfm base table
   ========================================================= */

-- Join the 'customer_registered' table to 'customer_transaction'
-- with valid users service
WITH customer_info AS (
    SELECT 
        ct.CustomerId AS customer_id,
        ct.Transaction_Id AS transaction_id,
        CAST(ct.Purchase_Date AS date) AS purchase_date,
        ct.gmv,
        cr.contract,
        cr.status,
        CAST(cr.created_date AS date) AS created_date,
        cr.stopdate AS stop_date,
        CASE
            WHEN stopdate <> '' THEN 
                CASE 
                    WHEN stopdate > @report_date 
                        THEN DATEDIFF(day, CAST(cr.created_date AS date), @report_date)
                    ELSE DATEDIFF(day, CAST(cr.created_date AS date), CAST(cr.stopdate AS date))
                END 
            ELSE DATEDIFF(day, CAST(cr.created_date AS date), @report_date)
        END AS contract_age
    FROM dbo.customer_transaction ct
    LEFT JOIN dbo.customer_registered cr 
        ON ct.customerid = cr.id
    WHERE cr.created_date IS NOT NULL
      AND cr.created_date <= @report_date
)

-- Include columns of 'contract_age' counted by days to normalize R-F-M scores
-- and write to the database
SELECT *
INTO dbo.customer_rfm
FROM customer_info;

-- No entries of 'stop_date' are NULL; it is either blank or filled
SELECT COUNT(*) AS stop_date_null_count
FROM dbo.customer_rfm
WHERE stop_date IS NULL;

-- Number of users continuing / discontinuing the service but still transacted
SELECT 
    status,
    COUNT(DISTINCT customer_id) AS number_of_customers
FROM dbo.customer_rfm
GROUP BY status
ORDER BY status;

/* =========================================================
   3. RFM Calculation & Analysis
   ========================================================= */

WITH customer_rfm_raw AS (
    SELECT 
        customer_id,
        contract_age,
        DATEDIFF(day, MAX(CAST(purchase_date AS date)), @report_date) AS recency,
        ROUND(
            COUNT(DISTINCT CAST(purchase_date AS date)) * 1.0 / 
            CASE WHEN contract_age = 0 THEN 1 ELSE contract_age END,
            5
        ) AS frequency,
        ROUND(
            SUM(gmv) * 1.0 / 
            CASE WHEN contract_age = 0 THEN 1 ELSE contract_age END,
            2
        ) AS monetary
    FROM dbo.customer_rfm
    GROUP BY customer_id, contract_age
),
customer_rfm_score_cte AS (
    SELECT
        customer_id,
        contract_age,
        recency,
        frequency,
        monetary,
        5 - NTILE(4) OVER (ORDER BY recency ASC) AS r_score,
        NTILE(4) OVER (ORDER BY frequency ASC) AS f_score,
        NTILE(4) OVER (ORDER BY monetary ASC) AS m_score
    FROM customer_rfm_raw
)

SELECT
    customer_id,
    contract_age,
    recency,
    frequency,
    monetary,
    r_score,
    f_score,
    m_score,
    CONCAT(r_score, f_score, m_score) AS rfm_code
INTO dbo.customer_rfm_score
FROM customer_rfm_score_cte;

/* =========================================================
   4. Customer Mapping
   ========================================================= */

SELECT 
    *,
    f_score + m_score AS fm_score,
    CASE
        WHEN r_score = 4 AND (f_score + m_score) >= 6 THEN 'Champions'
        WHEN r_score = 4 AND (f_score + m_score) < 6 THEN 'Promising'
        WHEN r_score = 3 AND (f_score + m_score) >= 6 THEN 'Loyal customers'
        WHEN r_score = 3 AND (f_score + m_score) < 6 THEN 'Potential loyalists'
        WHEN r_score = 2 AND (f_score + m_score) >= 6 THEN 'Need Attention!'
        WHEN r_score = 2 AND (f_score + m_score) < 6 THEN 'About to sleep'
        WHEN r_score = 1 AND (f_score + m_score) >= 6 THEN 'Can''t lose them'
        ELSE 'Lost / Hibernating'
    END AS customer_segment
INTO dbo.customer_mapping
FROM dbo.customer_rfm_score;

/* =========================================================
   5. Descriptive statistics for customer_mapping
   ========================================================= */

-- Number of customers by segment
SELECT 
    customer_segment,
    COUNT(*) AS number_of_customers
FROM dbo.customer_mapping
GROUP BY customer_segment
ORDER BY COUNT(*) DESC;

-- Number of customers by RFM code
SELECT 
    rfm_code,
    COUNT(customer_id) AS number_of_customers
FROM dbo.customer_mapping
GROUP BY rfm_code
ORDER BY COUNT(customer_id) DESC;

-- Recency Statistics
SELECT
    r_score,
    COUNT(*) AS number_of_customers,
    MIN(recency) AS min_recency,
    MAX(recency) AS max_recency,
    AVG(recency * 1.0) AS avg_recency
FROM dbo.customer_mapping
GROUP BY r_score
ORDER BY r_score;

-- Frequency Statistics
SELECT
    f_score,
    COUNT(*) AS number_of_customers,
    MIN(frequency) AS min_frequency,
    MAX(frequency) AS max_frequency,
    AVG(frequency * 1.0) AS avg_frequency
FROM dbo.customer_mapping
GROUP BY f_score
ORDER BY f_score;

-- Monetary Statistics
SELECT
    m_score,
    COUNT(*) AS number_of_customers,
    MIN(monetary) AS min_monetary,
    MAX(monetary) AS max_monetary,
    AVG(monetary * 1.0) AS avg_monetary
FROM dbo.customer_mapping
GROUP BY m_score
ORDER BY m_score;




	


 

