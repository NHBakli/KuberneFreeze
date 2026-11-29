CLUSTER ?= aws-perso
ANSIBLE := cd ansible && ansible-playbook -i inventories/$(CLUSTER)

.DEFAULT_GOAL := help
.PHONY: help secrets seal validate lint infra-plan infra-apply infra-destroy \
        provision reset backup-tls tunnel kubeconfig

help: ## List the targets
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-14s %s\n", $$1, $$2}'

secrets: ## Generate the vault and the sealing key (once)
	python3 scripts/init-secrets.py

seal: ## Reseal secrets from the vault (SECRETS="name ..." to limit)
	python3 scripts/seal-secrets.py $(SECRETS)

validate: ## Render every platform component and validate the schemas
	scripts/validate.sh $(if $(wildcard clusters/$(CLUSTER).yaml),$(CLUSTER),example)

lint: ## Run every linter
	yamllint --strict .
	cd ansible && ansible-lint
	shellcheck scripts/*.sh platform/argocd/files/*.sh
	terraform -chdir=terraform fmt -check -recursive
	cd terraform && tflint

infra-plan: ## Terraform plan of the AWS lab replica
	terraform -chdir=terraform init -input=false
	terraform -chdir=terraform plan -out=tfplan

infra-apply: ## Apply the reviewed plan (creates billable resources)
	terraform -chdir=terraform apply tfplan

infra-destroy: ## Destroy the AWS lab replica
	terraform -chdir=terraform destroy

provision: ## Provision the cluster with Ansible (idempotent)
	cd ansible && ansible-galaxy collection install -r requirements.yml
	$(ANSIBLE) site.yml

reset: ## Uninstall k3s from every node (asks for confirmation)
	@read -p "Uninstall k3s on $(CLUSTER)? Type yes: " ok && [ "$$ok" = yes ]
	$(ANSIBLE) reset.yml -e confirm_reset=yes

backup-tls: ## Save the Let's Encrypt certificates (encrypted)
	$(ANSIBLE) backup-tls.yml

tunnel: ## SSM tunnel to the API server on localhost:6443
	scripts/tunnel.sh $(CLUSTER)

kubeconfig: ## Write the OIDC kubeconfig (.kube/<cluster>-oidc.yaml)
	scripts/kubeconfig-oidc.sh $(CLUSTER)
