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
4. load the data: test_data.sql to test business_queries.sql and subrental.sql, index_analysis_data.sql for indexes.sql - follow the instructions in the file you choose;
5. you can run all business_queries.sql (Q1-Q4) one-by-one many times - it doesn't change the data;
6. transactions in subrental.sql change the data, so execute test_data.sql again each time the changes where made to get the same result