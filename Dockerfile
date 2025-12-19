# FROM dart:stable AS build

# WORKDIR /app

# COPY pubspec.* ./
# RUN dart pub get

# COPY . .
# RUN dart pub get --offline
# RUN dart compile exe /app/main.dart -o /app/server

# FROM debian:stable-slim

# RUN apt-get update && apt-get install -y \
#     ca-certificates \
#     && rm -rf /var/lib/apt/lists/*

# COPY --from=build /app/server /app/server
# COPY --from=build /app/.env.example /app/.env.example

# EXPOSE 8080

# CMD ["/app/server"]


# Stage 1: Build the executable
FROM dart:stable AS build

WORKDIR /app

# 1. Install dart_frog_cli
RUN dart pub global activate dart_frog_cli
ENV PATH="/root/.pub-cache/bin:${PATH}"

# 2. Copy dependencies and install
COPY pubspec.* ./
RUN dart pub get

# 3. Copy source code and generate the production build
COPY . .
RUN dart_frog build

# 4. Compile the generated production server
RUN dart compile exe build/bin/server.dart -o build/bin/server

# Stage 2: Create the runtime image
FROM debian:stable-slim

# Copy the compiled server from the build stage
COPY --from=build /app/build/bin/server /app/bin/server

# Start the server
EXPOSE 8080
CMD ["/app/bin/server"]