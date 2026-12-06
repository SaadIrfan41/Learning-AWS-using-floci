terraform {
  required_providers {
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
    }
  }
}

resource "local_file" "pet" {
  filename = "${path.module}/pet.txt"
  content  = "Terraform created this file."
}
