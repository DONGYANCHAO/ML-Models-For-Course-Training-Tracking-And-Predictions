from fastapi import FastAPI, HTTPException
from pydantic import BaseModel
import pandas as pd
import numpy as np
import joblib
import os
from typing import List, Dict, Any

app = FastAPI(title="ML Models Course Training API", version="1.0")

# 模型存储路径
MODEL_PATHS = {
    "training_success": "models/training_success_model.pkl",
    "delay_prediction": "models/delay_prediction_model.pkl",
    "bench_prediction": "models/bench_prediction_model.pkl",
    "sentiment_analysis": "models/sentiment_model.pkl"
}

# 数据模型
class EmployeeData(BaseModel):
    employee_id: str
    course_id: str
    department: str
    prior_training_count: int
    performance_score: float
    training_hours: float

class TrainingRecommendation(BaseModel):
    employee_id: str
    department: str
    skills: List[str]

# 健康检查端点
@app.get("/health")
async def health_check():
    return {"status": "healthy", "service": "ml-models-api"}

# 模型信息端点
@app.get("/models")
async def list_models():
    available_models = []
    for name, path in MODEL_PATHS.items():
        available_models.append({
            "name": name,
            "available": os.path.exists(path),
            "path": path
        })
    return {"models": available_models}

# 培训成功预测
@app.post("/predict/training-success")
async def predict_training_success(data: EmployeeData):
    try:
        features = pd.DataFrame([{
            "prior_training_count": data.prior_training_count,
            "performance_score": data.performance_score,
            "training_hours": data.training_hours,
            "department": data.department
        }])
        
        if os.path.exists(MODEL_PATHS["training_success"]):
            model = joblib.load(MODEL_PATHS["training_success"])
            prediction = model.predict(features)
            probability = model.predict_proba(features)[0][1] if hasattr(model, "predict_proba") else None
            
            return {
                "employee_id": data.employee_id,
                "course_id": data.course_id,
                "prediction": int(prediction[0]),
                "probability": float(probability) if probability else None,
                "will_complete": bool(prediction[0] > 0.5)
            }
        else:
            mock_prediction = np.random.randint(0, 2)
            return {
                "employee_id": data.employee_id,
                "course_id": data.course_id,
                "prediction": mock_prediction,
                "probability": float(np.random.rand()),
                "will_complete": bool(mock_prediction > 0.5),
                "note": "Using mock prediction - model not yet trained"
            }
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Prediction error: {str(e)}")

# 培训延迟预测
@app.post("/predict/delay")
async def predict_delay(data: EmployeeData):
    try:
        delay_risk = np.random.rand()
        expected_delay = np.random.randint(0, 72) if delay_risk > 0.5 else 0
        
        return {
            "employee_id": data.employee_id,
            "course_id": data.course_id,
            "delay_risk_score": float(delay_risk),
            "expected_delay_hours": expected_delay,
            "risk_level": "High" if delay_risk > 0.7 else "Medium" if delay_risk > 0.4 else "Low"
        }
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Delay prediction error: {str(e)}")

# 培训推荐
@app.post("/recommend")
async def get_recommendations(data: TrainingRecommendation):
    try:
        recommendations = [
            {"course_id": "ML001", "course_name": "机器学习基础", "priority": 0.9},
            {"course_id": "ML002", "course_name": "深度学习入门", "priority": 0.75},
            {"course_id": "ML003", "course_name": "NLP情感分析", "priority": 0.85},
            {"course_id": "ML004", "course_name": "XGBoost实战", "priority": 0.7}
        ]
        
        return {
            "employee_id": data.employee_id,
            "department": data.department,
            "recommendations": sorted(recommendations, key=lambda x: x["priority"], reverse=True)
        }
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Recommendation error: {str(e)}")

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="0.0.0.0", port=8000)
