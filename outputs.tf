output "api_url" {
  description = "Local HTTP endpoint for the API."
  value       = "http://localhost:${var.host_port}"
}

output "api_container_name" {
  description = "Name of the managed API container."
  value       = docker_container.api.name
}

output "redis_container_name" {
  description = "Name of the managed Redis container (private network only)."
  value       = docker_container.redis.name
}

output "network_name" {
  description = "Name of the private Docker network."
  value       = docker_network.app.name
}

output "redis_volume_name" {
  description = "Name of the persistent Docker volume mounted to Redis /data."
  value       = docker_volume.redis_data.name
}