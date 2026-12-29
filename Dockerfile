ARG BASE_IMAGE=opensuse/leap:16.0
FROM ${BASE_IMAGE}
COPY kairos-init /kairos-init
RUN /kairos-init -l debug -s install -m generic -t false --version v0.0.1-qa && /kairos-init -l debug -s init -m generic -t false --version v0.0.1-qa && rm /kairos-init
