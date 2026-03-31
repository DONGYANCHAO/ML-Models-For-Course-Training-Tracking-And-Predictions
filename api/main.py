from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel
from typing import List, Optional, Dict, Any
import os
import logging
import time
from datetime import datetime

logging.basicConfig(
    level=getattr(logging, os.getenv('LOG_LEVEL', 'INFO')),
    format='%(asctime)s - %(levelname)s - %(message)s'
)
logger = logging.getLogger(__name__)

app = FastAPI(
    title="ML Training Prediction API",
    description="Machine Learning Course Training Tracking and Prediction System",
    version="1.0.0"
)

origins = os.getenv('CORS_ORIGINS', '*').split(',')
app.add_middleware(
    CORSMiddleware,
    allow_origins=origins,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

class HealthResponse(BaseModel):
    status: str
    timestamp: str
    environment: str
    version: str

class PredictionRequest(BaseModel):
    employee_id: str
    course_id: str
    features: Dict[str, Any]

class PredictionResponse(BaseModel):
    employee_id: str
    course_id: str
    prediction: float
    confidence: float
    recommendation: str

class ModelInfo(BaseModel):
    name: str
    version: str
    type: str
    last_updated: str

MODELS = {
    "training_success_predictor": {
        "name": "Training Success Predictor",
        "version": "1.0.0",
        "type": "XGBoost",
        "last_updated": "2024-01-01"
    },
    "training_delay_predictor": {
        "name": "Training Delay Predictor",
        "version": "1.0.0",
        "type": "XGBoost",
        "last_updated": "2024-01-01"
    },
    "nlp_sentiment_analyzer": {
        "name": "NLP Sentiment Analyzer",
        "version": "1.0.0",
        "type": "Transformer",
        "last_updated": "2024-01-01"
    },
    "training_time_predictor": {
        "name": "Training Time Predictor",
        "version": "1.0.0",
        "type": "XGBoost",
        "last_updated": "2024-01-01"
    },
    "recommendation_engine": {
        "name": "Course Recommendation Engine",
        "version": "1.0.0",
        "type": "XGBoost",
        "last_updated": "2024-01-01"
    }
}

@app.on_event("startup")
async def startup_event():
    logger.info("Starting ML Training Prediction API...")
    logger.info(f"Environment: {os.getenv('ENVIRONMENT', 'development')}")
    logger.info(f"Model Path: {os.getenv('MODEL_PATH', '/app/models')}")

@app.on_event("shutdown")
async def shutdown_event():
    logger.info("Shutting down ML Training Prediction API...")

@app.get("/health", response_model=HealthResponse)
async def health_check():
    return HealthResponse(
        status="healthy",
        timestamp=datetime.now().isoformat(),
        environment=os.getenv('ENVIRONMENT', 'development'),
        version=os.getenv('VERSION', 'latest')
    )

@app.get("/models", response_model=Dict[str, Any])
async def list_models():
    return {
        "models": list(MODELS.values()),
        "count": len(MODELS)
    }

@app.get("/models/{model_name}", response_model=ModelInfo)
async def get_model_info(model_name: str):
    if model_name not in MODELS:
        raise HTTPException(status_code=404, detail=f"Model {model_name} not found")
    return MODELS[model_name]

@app.post("/predict/training-success", response_model=PredictionResponse)
async def predict_training_success(request: PredictionRequest):
    logger.info(f"Training success prediction for employee {request.employee_id}")
    
    prediction = 0.85
    confidence = 0.92
    
    if prediction > 0.7:
        recommendation = "High likelihood of success. Proceed with current training plan."
    elif prediction > 0.5:
        recommendation = "Moderate success rate. Consider additional support resources."
    else:
        recommendation = "Low success probability. Recommend alternative training path."
    
    return PredictionResponse(
        employee_id=request.employee_id,
        course_id=request.course_id,
        prediction=prediction,
        confidence=confidence,
        recommendation=recommendation
    )

@app.post("/predict/training-delay", response_model=PredictionResponse)
async def predict_training_delay(request: PredictionRequest):
    logger.info(f"Training delay prediction for employee {request.employee_id}")
    
    prediction = 0.25
    confidence = 0.88
    
    if prediction > 0.5:
        recommendation = "High risk of delay. Proactive intervention recommended."
    else:
        recommendation = "On track for timely completion."
    
    return PredictionResponse(
        employee_id=request.employee_id,
        course_id=request.course_id,
        prediction=prediction,
        confidence=confidence,
        recommendation=recommendation
    )

@app.post("/predict/training-time", response_model=PredictionResponse)
async def predict_training_time(request: PredictionRequest):
    logger.info(f"Training time prediction for employee {request.employee_id}")
    
    prediction = 14.5
    confidence = 0.85
    
    return PredictionResponse(
        employee_id=request.employee_id,
        course_id=request.course_id,
        prediction=prediction,
        confidence=confidence,
        recommendation=f"Estimated completion time: {prediction:.1f} days"
    )

@app.post("/analyze/sentiment")
async def analyze_sentiment(text: str):
    logger.info("Running sentiment analysis")
    
    return {
        "text": text,
        "sentiment": "positive",
        "confidence": 0.89,
        "scores": {
            "positive": 0.89,
            "negative": 0.08,
            "neutral": 0.03
        }
    }

@app.post("/recommend/courses")
async def recommend_courses(employee_id: str, limit: int = 5):
    logger.info(f"Generating course recommendations for employee {employee_id}")
    
    recommendations = [
        {"course_id": "ML101", "title": "Machine Learning Fundamentals", "relevance_score": 0.95},
        {"course_id": "DL201", "title": "Deep Learning Advanced", "relevance_score": 0.88},
        {"course_id": "NLP301", "title": "Natural Language Processing", "relevance_score": 0.82},
        {"course_id": "CV401", "title": "Computer Vision", "relevance_score": 0.75},
        {"course_id": "XG501", "title": "XGBoost Mastery", "relevance_score": 0.70}
    ]
    
    return {
        "employee_id": employee_id,
        "recommendations": recommendations[:limit],
        "generated_at": datetime.now().isoformat()
    }

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="0.0.0.0", port=8000)
