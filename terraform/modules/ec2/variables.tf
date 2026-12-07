variable "project_name" {
  description = "Project name"
  type        = string
}

variable "environment" {
  description = "Environment name"
  type        = string
}

variable "subnet_id" {
  description = "Public subnet ID where the EC2 instance will be deployed"
  type        = string
}

variable "security_group_id" {
  description = "Security group ID attached to the EC2 instance"
  type        = string
}

variable "instance_type" {
  description = "EC2 instance type"
  type        = string
  default     = "t3.medium"
}

variable "ami_id" {
  description = "Optional specific AMI ID. If empty, latest Ubuntu 22.04 LTS is used"
  type        = string
  default     = ""
}

variable "key_name" {
  description = "Name of the existing SSH key pair in AWS"
  type        = string
}

variable "root_volume_size" {
  description = "Size of the root EBS volume in GB"
  type        = number
  default     = 30
}

variable "existing_eip_allocation_id" {
  description = "Optional pre-allocated AWS Elastic IP Allocation ID (eipalloc-xxxx) to keep the IP fixed across destroy/apply"
  type        = string
  default     = ""
}

variable "existing_eip_public_ip" {
  description = "Optional pre-allocated AWS Elastic IPv4 address to keep the IP fixed across destroy/apply"
  type        = string
  default     = ""
}

