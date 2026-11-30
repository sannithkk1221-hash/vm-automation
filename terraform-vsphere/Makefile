ENV ?= dev
TF   = terraform -chdir=environments/$(ENV)

init:     ; $(TF) init
fmt:      ; terraform fmt -recursive
validate: ; $(TF) init -backend=false && $(TF) validate
plan:     ; $(TF) plan -out=tfplan
apply:    ; $(TF) apply tfplan
destroy:  ; $(TF) destroy
# usage: make plan ENV=prod
