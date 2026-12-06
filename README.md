# RentOVIA-Database
Database project for equipment rental and partner subrental.

The team: @Olha Cherniavska, @Viktoriia Usenko, @Ivan Turinskyi, @Anastasiia Khodot 

Practical group: 5. 

Instructor: Yaroslav Propoy

Database version: PostgreSQL 18.6 (Debian 18.6-1.pgdg13+2) on x86_64-pc-linux-gnu, compiled by gcc (Debian 14.2.0-19) 14.2.0, 64-bit

Execution order: 
1. start an empty database in Docker, PostgreSQL; 
2. open pgAdmin and log in the database;
3. copy to pgAdmin and execute the schema from 01_base_tables.sql;
4. load the data: 02_test_data.sql to test 03_business_queries.sql and 04_subrental.sql(and other transactions), 05_index_analysis_data.sql for 06_indexes.sql - follow the instructions in the file you test;
5. you can run all business_queries.sql (Q1-Q4) one-by-one many times - it doesn't change the data;
6. transactions in 04_subrental.sql and others(confirm, issue, inspect, and demo_... files) change the data, so execute 02_test_data.sql again each time the changes where made to get the same result;
7. the sequence of transactions follows the business operations: first confirm, then issue, then return, then inspect. but it is not necessary to execute each of them, you can test each separate one(may need changing reservation_id, but it is not necessary);
8. however, the demo_... sql files are different - each of them is a full process or use case with multiple steps, so treat them separately and do each required step in the files;
9. read all instructions and explanations that are written in comments of sql files before running the scripts.
10. good luck!