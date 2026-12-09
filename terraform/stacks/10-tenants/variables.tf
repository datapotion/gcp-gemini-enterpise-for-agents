# SERVICE : Terraform input variables (set by Cloud Build as TF_VAR_*)
# LAYER   : Deployment

variable "platform_project_id" {
  type = string
}

variable "team_a_project_id" {
  type = string
}

variable "region" {
  type = string
}
