FROM python:3.13-slim
RUN apt-get update && apt-get install -y --no-install-recommends openssl && rm -rf /var/lib/apt/lists/*
COPY . /app
RUN useradd -u 1000 station
USER station
EXPOSE 8443
ENTRYPOINT ["python3", "-u", "/app/station.py", "--data", "/data"]
CMD ["run"]
