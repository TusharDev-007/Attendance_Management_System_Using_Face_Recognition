-- =====================================================================
-- Face Recognition Based Attendance Management System
-- Database: SQLite (accessed from Flask through SQLAlchemy)
-- This file shows the schema as plain SQL, plus the kind of queries the
-- dashboards run. Sample data at the bottom lets you run everything.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. SCHEMA
-- ---------------------------------------------------------------------
PRAGMA foreign_keys = ON;

CREATE TABLE users (
    id            INTEGER PRIMARY KEY,
    username      VARCHAR(80)  NOT NULL UNIQUE,
    email         VARCHAR(120) NOT NULL UNIQUE,
    password_hash VARCHAR(200) NOT NULL,          -- hashed, never plain text
    role          VARCHAR(20)  NOT NULL,          -- 'teacher' or 'student'
    name          VARCHAR(100) NOT NULL,
    created_at    DATETIME DEFAULT CURRENT_TIMESTAMP,
    roll_number   VARCHAR(20)  UNIQUE,            -- students
    class_name    VARCHAR(20),                    -- students
    teacher_id    VARCHAR(20)  UNIQUE,            -- teachers
    department    VARCHAR(50),
    qualification VARCHAR(100),
    phone         VARCHAR(15)
);

CREATE TABLE subjects (
    id         INTEGER PRIMARY KEY,
    name       VARCHAR(100) NOT NULL,
    class_name VARCHAR(20)  NOT NULL,
    teacher_id INTEGER NOT NULL,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (teacher_id) REFERENCES users (id)
);

CREATE TABLE student_subjects (
    id          INTEGER PRIMARY KEY,
    student_id  INTEGER NOT NULL,
    subject_id  INTEGER NOT NULL,
    enrolled_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (student_id) REFERENCES users (id),
    FOREIGN KEY (subject_id) REFERENCES subjects (id),
    CONSTRAINT unique_enrollment UNIQUE (student_id, subject_id)  -- enrol once
);

CREATE TABLE attendance (
    id         INTEGER PRIMARY KEY,
    student_id INTEGER NOT NULL,
    subject_id INTEGER NOT NULL,
    date       DATE    NOT NULL,
    period     INTEGER NOT NULL,                  -- 1, 2, 3, 4 ...
    status     VARCHAR(10) NOT NULL,              -- 'present' or 'absent'
    marked_by  INTEGER NOT NULL,                  -- teacher who marked it
    marked_at  DATETIME DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (student_id) REFERENCES users (id),
    FOREIGN KEY (subject_id) REFERENCES subjects (id),
    FOREIGN KEY (marked_by)  REFERENCES users (id),
    -- one record per student, per subject, per date, per period:
    -- stops duplicate attendance if the camera recognises a face twice
    CONSTRAINT unique_attendance UNIQUE (student_id, subject_id, date, period)
);

-- ---------------------------------------------------------------------
-- 2. INDEXES (added to fix slow dashboard queries)
-- ---------------------------------------------------------------------
CREATE INDEX idx_attendance_student ON attendance (student_id);
CREATE INDEX idx_attendance_subject ON attendance (subject_id);
CREATE INDEX idx_attendance_date    ON attendance (date);
CREATE INDEX idx_user_role          ON users (role);
CREATE INDEX idx_subject_teacher    ON subjects (teacher_id);

-- ---------------------------------------------------------------------
-- 3. SAMPLE DATA (for testing the queries below)
-- ---------------------------------------------------------------------
INSERT INTO users (id, username, email, password_hash, role, name, roll_number, class_name) VALUES
 (1, 'asha',  'asha@x.com',  'hash', 'student', 'Asha',  'R01', 'CSE-A'),
 (2, 'bhanu', 'bhanu@x.com', 'hash', 'student', 'Bhanu', 'R02', 'CSE-A'),
 (3, 'chitra','chitra@x.com','hash', 'student', 'Chitra','R03', 'CSE-A');
INSERT INTO users (id, username, email, password_hash, role, name, teacher_id, department) VALUES
 (10, 'mrsingh', 'singh@x.com', 'hash', 'teacher', 'Mr. Singh', 'T01', 'CSE');

INSERT INTO subjects (id, name, class_name, teacher_id) VALUES
 (1, 'DBMS', 'CSE-A', 10),
 (2, 'Operating Systems', 'CSE-A', 10);

INSERT INTO student_subjects (student_id, subject_id) VALUES
 (1,1),(2,1),(3,1),(1,2),(2,2),(3,2);

INSERT INTO attendance (student_id, subject_id, date, period, status, marked_by) VALUES
 (1,1,'2026-12-01',1,'present',10),(1,1,'2026-12-02',1,'present',10),
 (1,1,'2026-12-03',1,'present',10),(1,1,'2026-12-04',1,'absent',10),
 (2,1,'2026-12-01',1,'present',10),(2,1,'2026-12-02',1,'absent',10),
 (2,1,'2026-12-03',1,'absent',10),(2,1,'2026-12-04',1,'absent',10),
 (3,1,'2026-12-01',1,'present',10),(3,1,'2026-12-02',1,'present',10),
 (1,2,'2026-12-01',2,'present',10),(2,2,'2026-12-01',2,'absent',10);

-- ---------------------------------------------------------------------
-- 4. QUERIES
-- ---------------------------------------------------------------------

-- Q1. Subject-wise attendance percentage for every student
--     (JOIN + GROUP BY + aggregate functions)
SELECT u.roll_number,
       u.name,
       s.name AS subject,
       COUNT(*) AS classes_held,
       SUM(CASE WHEN a.status = 'present' THEN 1 ELSE 0 END) AS classes_attended,
       ROUND(100.0 * SUM(CASE WHEN a.status = 'present' THEN 1 ELSE 0 END) / COUNT(*), 1) AS attendance_pct
FROM attendance a
JOIN users    u ON u.id = a.student_id
JOIN subjects s ON s.id = a.subject_id
GROUP BY u.id, u.roll_number, u.name, s.id, s.name
ORDER BY s.name, u.roll_number;

-- Q2. Students with attendance below 75% in any subject
--     (HAVING filters after grouping)
SELECT u.roll_number, u.name, s.name AS subject,
       ROUND(100.0 * SUM(CASE WHEN a.status = 'present' THEN 1 ELSE 0 END) / COUNT(*), 1) AS attendance_pct
FROM attendance a
JOIN users    u ON u.id = a.student_id
JOIN subjects s ON s.id = a.subject_id
GROUP BY u.id, u.roll_number, u.name, s.id, s.name
HAVING 100.0 * SUM(CASE WHEN a.status = 'present' THEN 1 ELSE 0 END) / COUNT(*) < 75
ORDER BY attendance_pct;

-- Q3. Date x period attendance matrix for one subject (DBMS)
--     (conditional aggregation to pivot rows into columns)
SELECT a.date,
       MAX(CASE WHEN a.period = 1 THEN a.status END) AS period_1,
       MAX(CASE WHEN a.period = 2 THEN a.status END) AS period_2,
       SUM(CASE WHEN a.status = 'present' THEN 1 ELSE 0 END) AS present_count
FROM attendance a
WHERE a.subject_id = 1
  AND a.student_id = 1
GROUP BY a.date
ORDER BY a.date;

-- Q4. Class summary for one subject on a date range:
--     present and absent counts per day
SELECT a.date,
       SUM(CASE WHEN a.status = 'present' THEN 1 ELSE 0 END) AS present,
       SUM(CASE WHEN a.status = 'absent'  THEN 1 ELSE 0 END) AS absent
FROM attendance a
WHERE a.subject_id = 1
  AND a.date BETWEEN '2026-12-01' AND '2026-12-31'
GROUP BY a.date
ORDER BY a.date;

-- Q5. Enrolled students who have no attendance record yet for a subject
--     (LEFT JOIN ... IS NULL anti-join)
SELECT u.roll_number, u.name, s.name AS subject
FROM student_subjects ss
JOIN users    u ON u.id = ss.student_id
JOIN subjects s ON s.id = ss.subject_id
LEFT JOIN attendance a
       ON a.student_id = ss.student_id AND a.subject_id = ss.subject_id
WHERE a.id IS NULL;

-- Q6. Teacher view: subjects taught and number of students enrolled
SELECT t.name AS teacher,
       s.name AS subject,
       COUNT(ss.student_id) AS students_enrolled
FROM subjects s
JOIN users t ON t.id = s.teacher_id
LEFT JOIN student_subjects ss ON ss.subject_id = s.id
GROUP BY t.id, t.name, s.id, s.name
ORDER BY t.name, s.name;

-- Q7. Subquery: students whose attendance in DBMS is below the class average
SELECT u.name,
       ROUND(100.0 * SUM(CASE WHEN a.status = 'present' THEN 1 ELSE 0 END) / COUNT(*), 1) AS pct
FROM attendance a
JOIN users u ON u.id = a.student_id
WHERE a.subject_id = 1
GROUP BY u.id, u.name
HAVING 100.0 * SUM(CASE WHEN a.status = 'present' THEN 1 ELSE 0 END) / COUNT(*) <
       (SELECT 100.0 * SUM(CASE WHEN status = 'present' THEN 1 ELSE 0 END) / COUNT(*)
        FROM attendance WHERE subject_id = 1);

-- Q8. The unique constraint at work: this second insert for the same
--     student, subject, date and period is rejected (UNIQUE constraint failed).
-- INSERT INTO attendance (student_id, subject_id, date, period, status, marked_by)
-- VALUES (1, 1, '2026-12-01', 1, 'present', 10);