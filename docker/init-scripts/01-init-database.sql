-- ============================================
-- ML课程培训跟踪与预测项目 - 数据库初始化脚本
-- ============================================

-- 创建扩展
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "pg_stat_statements";

-- 创建schema
CREATE SCHEMA IF NOT EXISTS ml_tracking;

-- 员工表
CREATE TABLE IF NOT EXISTS ml_tracking.employees (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    employee_id VARCHAR(50) UNIQUE NOT NULL,
    name VARCHAR(100) NOT NULL,
    department VARCHAR(100),
    position VARCHAR(100),
    join_date DATE,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- 课程表
CREATE TABLE IF NOT EXISTS ml_tracking.courses (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    course_id VARCHAR(50) UNIQUE NOT NULL,
    course_name VARCHAR(200) NOT NULL,
    category VARCHAR(100),
    difficulty_level VARCHAR(20),
    estimated_duration_hours INTEGER,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- 培训记录表
CREATE TABLE IF NOT EXISTS ml_tracking.training_records (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    employee_id UUID REFERENCES ml_tracking.employees(id),
    course_id UUID REFERENCES ml_tracking.courses(id),
    start_date DATE,
    expected_completion_date DATE,
    actual_completion_date DATE,
    status VARCHAR(50),
    progress_percentage INTEGER DEFAULT 0,
    time_spent_hours DECIMAL(10,2),
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- 模型预测记录表
CREATE TABLE IF NOT EXISTS ml_tracking.model_predictions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    model_name VARCHAR(100) NOT NULL,
    model_version VARCHAR(50),
    input_data JSONB,
    prediction_result JSONB,
    confidence_score DECIMAL(5,4),
    employee_id UUID REFERENCES ml_tracking.employees(id),
    course_id UUID REFERENCES ml_tracking.courses(id),
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- 模型性能监控表
CREATE TABLE IF NOT EXISTS ml_tracking.model_metrics (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    model_name VARCHAR(100) NOT NULL,
    model_version VARCHAR(50),
    metric_name VARCHAR(100) NOT NULL,
    metric_value DECIMAL(10,6),
    recorded_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- 创建索引
CREATE INDEX idx_employees_department ON ml_tracking.employees(department);
CREATE INDEX idx_training_records_employee ON ml_tracking.training_records(employee_id);
CREATE INDEX idx_training_records_course ON ml_tracking.training_records(course_id);
CREATE INDEX idx_training_records_status ON ml_tracking.training_records(status);
CREATE INDEX idx_predictions_model ON ml_tracking.model_predictions(model_name);
CREATE INDEX idx_predictions_created ON ml_tracking.model_predictions(created_at);

-- 创建更新时间触发器
CREATE OR REPLACE FUNCTION update_updated_at_column()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = CURRENT_TIMESTAMP;
    RETURN NEW;
END;
$$ language 'plpgsql';

CREATE TRIGGER update_employees_updated_at
    BEFORE UPDATE ON ml_tracking.employees
    FOR EACH ROW
    EXECUTE FUNCTION update_updated_at_column();

CREATE TRIGGER update_training_records_updated_at
    BEFORE UPDATE ON ml_tracking.training_records
    FOR EACH ROW
    EXECUTE FUNCTION update_updated_at_column();

-- 插入示例数据
INSERT INTO ml_tracking.courses (course_id, course_name, category, difficulty_level, estimated_duration_hours)
VALUES 
    ('C001', 'Python基础', '编程', '初级', 40),
    ('C002', '机器学习入门', 'AI/ML', '中级', 60),
    ('C003', '深度学习进阶', 'AI/ML', '高级', 80),
    ('C004', '数据可视化', '数据分析', '初级', 30),
    ('C005', 'NLP情感分析', 'AI/ML', '高级', 70)
ON CONFLICT (course_id) DO NOTHING;
