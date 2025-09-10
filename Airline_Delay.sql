CREATE DATABASE airline_delay;

CREATE TABLE airlines (
    iata_code VARCHAR PRIMARY KEY,
    airline_name VARCHAR
);

CREATE TABLE airports (
    iata_code VARCHAR PRIMARY KEY,
    airport_name VARCHAR,
    city VARCHAR,
    state VARCHAR,
    country VARCHAR,
    latitude FLOAT,
    longitude FLOAT
);

CREATE TABLE flights (
    year INT,
    month INT,
    day INT,
    day_of_week INT,
    airline VARCHAR,
    flight_number VARCHAR,
    tail_number VARCHAR,
    origin_airport VARCHAR,
    destination_airport VARCHAR,
    scheduled_departure INT,
    departure_time INT,
    departure_delay FLOAT,
    taxi_out FLOAT,
    wheels_off INT,
    scheduled_time FLOAT,
    elapsed_time FLOAT,
    air_time FLOAT,
    distance FLOAT,
    wheels_on INT,
    taxi_in FLOAT,
    scheduled_arrival INT,
    arrival_time INT,
    arrival_delay FLOAT,
    diverted INT,
    cancelled INT,
    cancellation_reason VARCHAR,
    air_system_delay FLOAT,
    security_delay FLOAT,
    airline_delay FLOAT,
    late_aircraft_delay FLOAT,
    weather_delay FLOAT
);

SELECT COUNT(*) FROM airlines;
SELECT * FROM airlines LIMIT 5;

SELECT COUNT(*) FROM airports;
SELECT * FROM airlines LIMIT 5;

SELECT COUNT(*) FROM flights;
SELECT * FROM flights LIMIT 5;

ALTER TABLE flights ADD COLUMN flight_date DATE;
UPDATE flights
SET flight_date = TO_DATE(CONCAT(year, '-', month, '-', day), 'YYYY-MM-DD');

ALTER TABLE flights ADD COLUMN scheduled_departure_ts TIMESTAMP;
ALTER TABLE flights ADD COLUMN departure_time_ts TIMESTAMP;
ALTER TABLE flights ADD COLUMN scheduled_arrival_ts TIMESTAMP;
ALTER TABLE flights ADD COLUMN arrival_time_ts TIMESTAMP;
UPDATE flights
SET scheduled_departure_ts = flight_date + 
    INTERVAL '1 minute' * ((scheduled_departure / 100) * 60 + (scheduled_departure % 100));
UPDATE flights
SET departure_time_ts = CASE 
    WHEN departure_time IS NOT NULL 
    THEN flight_date + INTERVAL '1 minute' * ((departure_time / 100) * 60 + (departure_time % 100)) 
    ELSE NULL 
END;
UPDATE flights
SET scheduled_arrival_ts = flight_date + 
    INTERVAL '1 minute' * ((scheduled_arrival / 100) * 60 + (scheduled_arrival % 100));
UPDATE flights
SET arrival_time_ts = CASE 
    WHEN arrival_time IS NOT NULL 
    THEN flight_date + INTERVAL '1 minute' * ((arrival_time / 100) * 60 + (arrival_time % 100)) 
    ELSE NULL 
END;

ALTER TABLE flights ADD COLUMN cancellation_reason_desc VARCHAR;
UPDATE flights
SET cancellation_reason_desc = CASE
    WHEN cancellation_reason = 'A' THEN 'Airline/Carrier'
    WHEN cancellation_reason = 'B' THEN 'Weather'
    WHEN cancellation_reason = 'C' THEN 'National Airspace System'
    WHEN cancellation_reason = 'D' THEN 'Security'
    ELSE 'Not Cancelled'
END;

CREATE OR REPLACE VIEW flight_analysis AS
SELECT 
    f.*,
    al.airline_name,
    ao.airport_name AS origin_name,
    ao.city AS origin_city,
    ao.state AS origin_state,
    ad.airport_name AS dest_name,
    ad.city AS dest_city,
    ad.state AS dest_state
FROM flights f
JOIN airlines al ON f.airline = al.iata_code
JOIN airports ao ON f.origin_airport = ao.iata_code
JOIN airports ad ON f.destination_airport = ad.iata_code;

-- KPI: Overall Flight Volume & Disruption Rates
SELECT 
    COUNT(*) AS total_flights,
    SUM(CASE WHEN cancelled = 1 THEN 1 ELSE 0 END) AS cancelled_flights,
    SUM(CASE WHEN diverted = 1 THEN 1 ELSE 0 END) AS diverted_flights,
    ROUND(100.0 * SUM(CASE WHEN cancelled = 1 THEN 1 ELSE 0 END) / COUNT(*), 2) AS cancellation_rate_pct,
    ROUND(100.0 * SUM(CASE WHEN diverted = 1 THEN 1 ELSE 0 END) / COUNT(*), 2) AS diversion_rate_pct
FROM flight_analysis;

-- KPI: Average Delays (in Minutes)
SELECT 
    ROUND(AVG(arrival_delay)::NUMERIC, 2) AS avg_arrival_delay,
    ROUND(AVG(departure_delay)::NUMERIC, 2) AS avg_departure_delay,
    MIN(arrival_delay) AS min_arrival_delay,
    MAX(arrival_delay) AS max_arrival_delay
FROM flight_analysis
WHERE cancelled = 0;

-- KPI: On-Time Performance Rate (Arrivals <= 15 minutes delay)
SELECT 
    ROUND(100.0 * SUM(CASE WHEN arrival_delay <= 15 THEN 1 ELSE 0 END) / COUNT(*), 2) AS otp_rate_pct
FROM flight_analysis
WHERE cancelled = 0;

-- KPI: Cancellation Reasons Breakdown (% Share)
SELECT 
    cancellation_reason_desc,
    COUNT(*) AS cancelled_flights,
    ROUND(100.0 * COUNT(*) / (SELECT COUNT(*) FROM flight_analysis WHERE cancelled = 1), 2) AS percentage
FROM flight_analysis
WHERE cancelled = 1
GROUP BY cancellation_reason_desc
ORDER BY cancelled_flights DESC;

-- KPI: Average Delay, OTP, and Cancellation Rate by Airline
SELECT 
    airline_name,
    ROUND(AVG(arrival_delay)::NUMERIC, 2) AS avg_arrival_delay,
    ROUND(AVG(departure_delay)::NUMERIC, 2) AS avg_departure_delay,
    ROUND(100.0 * SUM(CASE WHEN arrival_delay <= 15 THEN 1 ELSE 0 END)::NUMERIC / COUNT(*), 2) AS otp_rate_pct,
    ROUND(100.0 * SUM(CASE WHEN cancelled = 1 THEN 1 ELSE 0 END)::NUMERIC / COUNT(*), 2) AS cancellation_rate_pct
FROM flight_analysis
GROUP BY airline_name
ORDER BY avg_arrival_delay DESC;

-- KPI: Top 10 Origin Airports by Avg Arrival Delay
SELECT 
  origin_airport,
  origin_name,
  origin_city,
  COUNT(*) AS total_flights,
  ROUND(CAST(AVG(arrival_delay) AS NUMERIC), 2) AS avg_arrival_delay,
  ROUND(100.0 * SUM(CASE WHEN arrival_delay <= 15 THEN 1 ELSE 0 END)::NUMERIC / COUNT(*), 2) AS otp_rate_pct
FROM flight_analysis
GROUP BY origin_airport, origin_name, origin_city
ORDER BY avg_arrival_delay DESC
LIMIT 10;


-- KPI: Top 10 Destination Airports by Avg Arrival Delay
SELECT 
  destination_airport,
  dest_name,
  dest_city,
  COUNT(*) AS total_flights,
  ROUND(CAST(AVG(arrival_delay) AS NUMERIC), 2) AS avg_arrival_delay
FROM flight_analysis
GROUP BY destination_airport, dest_name, dest_city
ORDER BY avg_arrival_delay DESC
LIMIT 10;

-- KPI 8: Monthly Flight Trends – Volume, Avg Delay, and Cancellation Rate
SELECT 
    month,
    COUNT(*) AS total_flights,
    ROUND(CAST(AVG(arrival_delay) AS NUMERIC), 2) AS avg_arrival_delay,
    ROUND(CAST(100.0 * SUM(CASE WHEN cancelled = 1 THEN 1 ELSE 0 END) AS NUMERIC) / COUNT(*), 2) AS cancellation_rate_pct
FROM flight_analysis
GROUP BY month
ORDER BY month;

-- KPI 9: Average Departure Delay by Hour of Day
SELECT 
    EXTRACT(HOUR FROM scheduled_departure_ts) AS hour_of_day,
    ROUND(CAST(AVG(departure_delay) AS NUMERIC), 2) AS avg_departure_delay
FROM flight_analysis
WHERE cancelled = 0
GROUP BY hour_of_day
ORDER BY hour_of_day;

-- KPI 10: Total Delay Minutes by Cause (Airline, Weather, NAS, Security, Late Aircraft)
SELECT 
    ROUND(SUM(COALESCE(airline_delay, 0))::NUMERIC, 2) AS total_airline_delay,
    ROUND(SUM(COALESCE(weather_delay, 0))::NUMERIC, 2) AS total_weather_delay,
    ROUND(SUM(COALESCE(air_system_delay, 0))::NUMERIC, 2) AS total_nas_delay,
    ROUND(SUM(COALESCE(security_delay, 0))::NUMERIC, 2) AS total_security_delay,
    ROUND(SUM(COALESCE(late_aircraft_delay, 0))::NUMERIC, 2) AS total_late_aircraft_delay
FROM flight_analysis
WHERE cancelled = 0;

-- KPI 11: Average Delays by Day of the Week
SELECT 
    CASE day_of_week
        WHEN 1 THEN 'Monday'
        WHEN 2 THEN 'Tuesday'
        WHEN 3 THEN 'Wednesday'
        WHEN 4 THEN 'Thursday'
        WHEN 5 THEN 'Friday'
        WHEN 6 THEN 'Saturday'
        WHEN 7 THEN 'Sunday'
    END AS weekday,
    COUNT(*) AS total_flights,
    ROUND(CAST(AVG(arrival_delay) AS NUMERIC), 2) AS avg_arrival_delay,
    ROUND(CAST(AVG(departure_delay) AS NUMERIC), 2) AS avg_departure_delay,
    ROUND(CAST(SUM(CASE WHEN cancelled = 1 THEN 1 ELSE 0 END) AS NUMERIC) / COUNT(*) * 100, 2) AS cancellation_rate_pct
FROM flight_analysis
GROUP BY day_of_week
ORDER BY day_of_week;

-- KPI 12: Average Arrival Delay by Route (Origin → Destination)
SELECT 
    origin_airport,
    origin_city,
    destination_airport,
    dest_city,
    COUNT(*) AS total_flights,
    ROUND(CAST(AVG(arrival_delay) AS NUMERIC), 2) AS avg_arrival_delay
FROM flight_analysis
WHERE cancelled = 0
GROUP BY origin_airport, origin_city, destination_airport, dest_city
HAVING COUNT(*) > 100  -- Filter out rare routes
ORDER BY avg_arrival_delay DESC
LIMIT 20;

-- KPI 13: Average Arrival Delay by Distance Range (Binned)
SELECT 
    CASE 
        WHEN distance <= 250 THEN '0–250 mi'
        WHEN distance <= 500 THEN '251–500 mi'
        WHEN distance <= 1000 THEN '501–1000 mi'
        WHEN distance <= 1500 THEN '1001–1500 mi'
        WHEN distance <= 2000 THEN '1501–2000 mi'
        WHEN distance <= 2500 THEN '2001–2500 mi'
        ELSE '2501+ mi'
    END AS distance_range,
    COUNT(*) AS total_flights,
    ROUND(CAST(AVG(arrival_delay) AS NUMERIC), 2) AS avg_arrival_delay
FROM flight_analysis
WHERE cancelled = 0
GROUP BY distance_range
ORDER BY 
    MIN(distance);  -- maintains bin order

-- KPI 14: Delay Cause Breakdown by Airline (Total Minutes)
SELECT 
    airline_name,
    ROUND(SUM(COALESCE(airline_delay, 0))::NUMERIC, 2) AS airline_delay_total,
    ROUND(SUM(COALESCE(weather_delay, 0))::NUMERIC, 2) AS weather_delay_total,
    ROUND(SUM(COALESCE(air_system_delay, 0))::NUMERIC, 2) AS nas_delay_total,
    ROUND(SUM(COALESCE(security_delay, 0))::NUMERIC, 2) AS security_delay_total,
    ROUND(SUM(COALESCE(late_aircraft_delay, 0))::NUMERIC, 2) AS late_aircraft_delay_total
FROM flight_analysis
WHERE cancelled = 0
GROUP BY airline_name
ORDER BY airline_name;	

-- KPI 15: Heatmap - Average Departure Delay by Day of Week and Hour
SELECT 
    CASE day_of_week
        WHEN 1 THEN 'Monday'
        WHEN 2 THEN 'Tuesday'
        WHEN 3 THEN 'Wednesday'
        WHEN 4 THEN 'Thursday'
        WHEN 5 THEN 'Friday'
        WHEN 6 THEN 'Saturday'
        WHEN 7 THEN 'Sunday'
    END AS weekday,
    EXTRACT(HOUR FROM scheduled_departure_ts) AS hour_of_day,
    COUNT(*) AS total_flights,
    ROUND(CAST(AVG(departure_delay) AS NUMERIC), 2) AS avg_departure_delay
FROM flight_analysis
WHERE cancelled = 0
GROUP BY day_of_week, weekday, hour_of_day
ORDER BY day_of_week, hour_of_day;