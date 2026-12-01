resource "docker_network" "app" {
  name = "cs454-p3-${var.environment}-net"
}

resource "docker_volume" "redis_data" {
  name = "cs454-p3-${var.environment}-redis-data"
}

resource "docker_image" "redis" {
  name = var.redis_image
}

resource "docker_image" "api" {
  name         = var.api_image
  keep_locally = true
}

resource "docker_container" "redis" {
  name    = "cs454-p3-${var.environment}-redis"
  image   = docker_image.redis.image_id
  restart = "unless-stopped"

  networks_advanced {
    name    = docker_network.app.name
    aliases = ["redis"]
  }

  volumes {
    volume_name    = docker_volume.redis_data.name
    container_path = "/data"
  }
}

resource "docker_container" "api" {
  name    = "cs454-p3-${var.environment}-api"
  image   = docker_image.api.image_id
  restart = "unless-stopped"

  env = [
    "PORT=3000",
    "SERVICE_NAME=cs454-p3-api-${var.environment}",
    "REDIS_HOST=${docker_container.redis.name}",
    "REDIS_PORT=6379",
  ]

  networks_advanced {
    name = docker_network.app.name
  }

  ports {
    internal = 3000
    external = var.host_port
  }

  depends_on = [docker_container.redis]
}