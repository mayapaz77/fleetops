FROM python:3.14-slim

RUN useradd -m -s /bin/bash fleetops

RUN apt-get update && \
    apt-get install -y --no-install-recommends openssh-client && \
    rm -rf /var/lib/apt/lists/*

USER fleetops

WORKDIR /home/fleetops

COPY --chown=fleetops:fleetops monitor.py .

CMD ["python3", "monitor.py"]
