FROM python:3.12-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY proto proto
COPY generer.sh .
COPY tontinet tontinet
# Les souches gRPC sont régénérées à partir du contrat à chaque construction
RUN sh generer.sh
ENV PYTHONUNBUFFERED=1
EXPOSE 8000 50051
CMD ["python", "-m", "tontinet.app"]
