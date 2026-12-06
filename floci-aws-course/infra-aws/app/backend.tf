# Keep the state in the bucket made by ../bootstrap.
# A backend block can't use variables: replace the account ID with yours
# (bootstrap prints the full bucket name as `state_bucket`).

terraform {
  backend "s3" {
    bucket       = "todo-tfstate-111122223333"
    key          = "todo-app/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true # a "<key>.tflock" object while a command runs
  }
}
