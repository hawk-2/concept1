FROM debian:bookworm-slim

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates libfontconfig1 libgl1 libx11-6 libxrandr2 libxcursor1 libxi6 libxinerama1 \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /game
COPY --chmod=755 build/linux/VerticalFPS.x86_64 ./
COPY build/linux/VerticalFPS.pck ./
EXPOSE 8080
ENTRYPOINT ["./VerticalFPS.x86_64", "--headless", "--", "--server", "--port=8080"]
