terraform {
    required_providers {
        docker = {
          source  = "kreuzwerker/docker"
          version = "4.5.0"
        }
    }
}

provider "docker" {
  host = "unix:///var/run/docker.sock"
}

resource "docker_image" "frrouting" {
    name = "quay.io/frrouting/frr:10.7.0"
}

# A network that links the internet router
# to Accra
resource "docker_network" "internet_accra" {
    name = "internet_accra"
    driver = "bridge"

    ipam_config {
        subnet = "10.0.1.0/29"
        gateway = "10.0.1.6"
    }
}

# A network that links the internet router
# to Berlin
resource "docker_network" "internet_berlin" {
    name = "internet_berlin"
    driver = "bridge"

    ipam_config {
        subnet = "10.0.2.0/29"
        gateway = "10.0.2.6"
    }
}

# This is the internet facing router which would use BGP
# to learn how to reach the Berlin and Accra routers
resource "docker_container" "router_internet" {
    name = "router_internet"
    image = docker_image.frrouting.image_id

    command = [
        "sh",
        "-c",
        "apk add --no-cache curl && exec /usr/lib/frr/docker-start"
    ]

    # We check if the bgpd process is running, if not it's not healthy
    healthcheck {
        test         = ["CMD-SHELL", "pgrep -a bgpd || exit 1"]
        interval     = "2s"
        timeout      = "1s"
        retries      = 3
        start_period = "5s"
    }
    
    capabilities {
      add = [
        "NET_ADMIN",
        "NET_RAW",
        "SYS_ADMIN"
      ]
    }

    networks_advanced {
        name = docker_network.internet_accra.name
        ipv4_address = "10.0.1.1"
    }

    networks_advanced {
        name = docker_network.internet_berlin.name
        ipv4_address = "10.0.2.1"
    }

    volumes {
        host_path = abspath("${path.module}/config/internet_frr.conf")
        container_path = "/etc/frr/frr.conf"
    }

    volumes {
        host_path = abspath("${path.module}/config/daemons")
        container_path = "/etc/frr/daemons"
    }
}

resource "docker_container" "router_accra" {
    name = "router_accra"
    image = docker_image.frrouting.image_id

    # We check if the bgpd process is running, if not it's not healthy
    healthcheck {
        test         = ["CMD-SHELL", "pgrep -a bgpd || exit 1"]
        interval     = "2s"
        timeout      = "1s"
        retries      = 3
        start_period = "5s"
    }

    capabilities {
      add = [
        "NET_ADMIN",
        "NET_RAW",
        "SYS_ADMIN"
      ]
    }

    networks_advanced {
        name = docker_network.internet_accra.name
        ipv4_address = "10.0.1.2"
    }

    # This links the accra router to the accra app so 
    # that the app can be reached through the router.
    networks_advanced {
        name         = docker_network.local_accra.name
        ipv4_address = "10.0.3.1"
    }

    volumes {
        host_path = abspath("${path.module}/config/accra_frr.conf")
        container_path = "/etc/frr/frr.conf"
    }
    
    volumes {
        host_path = abspath("${path.module}/config/daemons")
        container_path = "/etc/frr/daemons"
    }
}

resource "docker_container" "router_berlin" {
    name = "router_berlin"
    image = docker_image.frrouting.image_id

    # We check if the bgpd process is running, if not it's not healthy
    healthcheck {
        test         = ["CMD-SHELL", "pgrep -a bgpd || exit 1"]
        interval     = "2s"
        timeout      = "1s"
        retries      = 3
        start_period = "5s"
    }

    capabilities {
      add = [
        "NET_ADMIN",
        "NET_RAW",
        "SYS_ADMIN"
      ]
    }

    networks_advanced {
        name = docker_network.internet_berlin.name
        ipv4_address = "10.0.2.2"
    }

    # This links the berlin router to the berlin app so 
    # that the app can be reached through the router.
    networks_advanced {
        name         = docker_network.local_berlin.name
        ipv4_address = "10.0.4.1"
    }

    volumes {
        host_path = abspath("${path.module}/config/berlin_frr.conf")
        container_path = "/etc/frr/frr.conf"
    }

    volumes {
        host_path = abspath("${path.module}/config/daemons")
        container_path = "/etc/frr/daemons"
    }
}

# This network links the accra app to the router
resource "docker_network" "local_accra" {
    name = "app_accra"
    driver = "bridge"

    ipam_config {
        subnet = "10.0.3.0/29"
        gateway = "10.0.3.6"
    }
}

# This network links the berlin app to the router
resource "docker_network" "local_berlin" {
    name = "app_berlin"
    driver = "bridge"

    ipam_config {
        subnet = "10.0.4.0/29"
        gateway = "10.0.4.6"
    }
}

resource "docker_container" "app_accra" {
    name = "app_accra"
    image = "alpine:3.23.5"

    command = [
        "sh",
        "-c",
        "apk add --no-cache iproute2 busybox-extras && mkdir -p /www && echo 'Hello from Accra' > /www/index.html && httpd -f -p 80 -h /www"
    ]

    capabilities {
        add = [
            "NET_ADMIN"
        ]
    }

    networks_advanced {
        name         = docker_network.local_accra.name
        ipv4_address = "10.0.3.2"
    }

    healthcheck {
        test     = ["CMD-SHELL", "nc -z -w 1 127.0.0.1 80 || exit 1"]
        interval = "2s"
        timeout  = "1s"
        retries  = 5
        start_period = "5s"
    }
}

resource "docker_container" "app_berlin" {
    name = "app_berlin"
    image = "alpine:3.23.5"

    command = [
        "sh",
        "-c",
        "apk add --no-cache iproute2 busybox-extras && mkdir -p /www && echo 'Hello from Berlin' > /www/index.html && httpd -f -p 80 -h /www"
    ]

    capabilities {
        add = [
            "NET_ADMIN"
        ]
    }

    networks_advanced {
        name         = docker_network.local_berlin.name
        ipv4_address = "10.0.4.2"
    }

    healthcheck {
        test     = ["CMD-SHELL", "nc -z -w 1 127.0.0.1 80 || exit 1"]
        interval = "2s"
        timeout  = "1s"
        retries  = 5
        start_period = "5s"
    }
}

variable "anycast_ip" {
    description = "The anycast IP address that will be used to reach the app instances."
    type        = string
    default     = "10.10.10.10/32"
}

resource "terraform_data" "extra_setup" {
    # hacky but this forces it to re-run this each time
    triggers_replace = [
        timestamp()
    ]

    # Ensure all containers are created
    depends_on = [
        docker_container.router_accra,
        docker_container.router_berlin,
        docker_container.router_internet,
        docker_container.app_accra,
        docker_container.app_berlin
    ]

    provisioner "local-exec" {
        command = <<EOT
        echo "Waiting for services to become healthy..."
        until [ "$(docker inspect -f '{{.State.Health.Status}}' ${docker_container.app_accra.name})" = "healthy" ] && \
                [ "$(docker inspect -f '{{.State.Health.Status}}' ${docker_container.app_berlin.name})" = "healthy" ] && \
                [ "$(docker inspect -f '{{.State.Health.Status}}' ${docker_container.router_accra.name})" = "healthy" ] && \
                [ "$(docker inspect -f '{{.State.Health.Status}}' ${docker_container.router_berlin.name})" = "healthy" ] && \
                [ "$(docker inspect -f '{{.State.Health.Status}}' ${docker_container.router_internet.name})" = "healthy" ]; do
            sleep 1
        done
        echo "All services are healthy! Moving to the next step..."
        EOT
    }

    # We add routes for the routers to be able to reach the app instances through
    # the Anycast IP
    provisioner "local-exec" {
        command = "docker exec ${docker_container.router_accra.name} ip route replace ${var.anycast_ip} via 10.0.3.2"
    }

    provisioner "local-exec" {
        command = "docker exec ${docker_container.router_berlin.name} ip route replace ${var.anycast_ip} via 10.0.4.2"
    }

    # We then add the Anycast IP to the loopback interface of the app containers
    # so that they can respond to requests sent to that IP.
    provisioner "local-exec" {
        command = "docker exec ${docker_container.app_accra.name} ip addr replace ${var.anycast_ip} dev lo"
    }

    provisioner "local-exec" {
        command = "docker exec ${docker_container.app_berlin.name} ip addr replace ${var.anycast_ip} dev lo"
    }

    # We set the default route of the app containers to point to their respective routers
    provisioner "local-exec" {
        command = "docker exec ${docker_container.app_accra.name} ip route replace default via 10.0.3.1"
    }

    provisioner "local-exec" {
        command = "docker exec ${docker_container.app_berlin.name} ip route replace default via 10.0.4.1"
    }
}