FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
    openjdk-25-jdk ca-certificates curl wget git jq python3 iproute2 tzdata tini \
    && rm -rf /var/lib/apt/lists/*
RUN curl -fsSL https://storage.googleapis.com/git-repo-downloads/repo -o /usr/local/bin/repo \
    && chmod 0755 /usr/local/bin/repo
ENV JAVA_HOME=/usr/lib/jvm/java-25-openjdk-amd64
ENV PATH="${JAVA_HOME}/bin:${PATH}"
ENV USER=container
ENV HOME=/home/container
RUN java -version && javac -version && repo --version && useradd -m -d /home/container container
WORKDIR /home/container
COPY --chmod=755 entrypoint.sh /entrypoint.sh
USER container
ENTRYPOINT ["/usr/bin/tini", "-g", "--"]
CMD ["/bin/bash", "/entrypoint.sh"]
