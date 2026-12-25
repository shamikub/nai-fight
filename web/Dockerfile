FROM python:3.13-slim
WORKDIR /srv
COPY web web
COPY data/moves data/moves
COPY assets/chars assets/chars
COPY assets/audio assets/audio
COPY assets/stages assets/stages
COPY assets/fx assets/fx
COPY assets/fonts assets/fonts
COPY assets/items assets/items
COPY assets/icons assets/icons
RUN useradd -m web
USER web
ENV PYTHONUNBUFFERED=1 SPECTATE_FEED=0.0.0.0:7779
EXPOSE 7778/tcp
CMD ["python3", "web/spectate.py"]
