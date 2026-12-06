FROM python:3.12-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY prestataire.py .
ENV PYTHONUNBUFFERED=1
EXPOSE 9000
# HTTPS (RG7) : certificat monté par le docker-compose dans /tls
CMD ["uvicorn", "prestataire:app", "--host", "0.0.0.0", "--port", "9000", "--log-level", "warning", \
     "--ssl-certfile", "/tls/serveur.crt", "--ssl-keyfile", "/tls/serveur.key"]
