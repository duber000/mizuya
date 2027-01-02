FROM golang:1.27.5 AS builder
WORKDIR /src

# The compiler pin tracks the repo's go.mod stdlib pin. It must not fall
# behind: `kukicha build` extracts the compiler's own stdlib, so an older
# compiler has no stdlib/skills and the build fails.
ARG KUKICHA_VERSION=0.87.4
RUN go install kukicha.org/kukicha/cmd/kukicha@v${KUKICHA_VERSION} && kukicha version

COPY . .

RUN CGO_ENABLED=0 kukicha build --no-line-directives . && mv src /mizuya

# Runtime stage — distroless (no shell; ca-certificates included)
FROM gcr.io/distroless/static-debian12
COPY --from=builder --chown=65532:65532 /mizuya /mizuya
USER 65532
ENTRYPOINT ["/mizuya"]
