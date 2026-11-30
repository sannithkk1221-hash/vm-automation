# One state file per environment. Local is the default so this works on day one.
# Move to a remote backend before more than one person runs apply.
terraform {
  backend "local" {
    path = "terraform.tfstate"
  }

  # Example: S3-compatible storage (MinIO, Ceph) or AWS S3. Keep the key unique per env.
  # backend "s3" {
  #   bucket = "tfstate-vmware"
  #   key    = "prod/vsphere-vms.tfstate"
  #   region = "us-east-1"
  # }

  # Example: GitLab managed state
  # backend "http" {}
}
