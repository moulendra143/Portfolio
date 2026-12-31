# Build stage
FROM node:22-alpine AS build
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY . .
# The API URL will be injected during build or via Nginx proxy
ARG VITE_API_BASE_URL
ENV VITE_API_BASE_URL=$VITE_API_BASE_URL
RUN npm run build

# Production stage
FROM nginx:stable-alpine
COPY --from=build /app/dist /usr/share/nginx/html
COPY nginx/default.conf nginx/00-common.conf /etc/nginx/conf.d/
COPY nginx/site.conf nginx/proxy.conf /etc/nginx/snippets/
EXPOSE 80
CMD ["nginx", "-g", "daemon off;"]
