.PHONY: up deploy test load-test down validate

up:            ## start LocalStack + kind
	bash scripts/up.sh

deploy:        ## build image, terraform apply local env, helm deploy app
	bash scripts/deploy.sh

test:          ## OAuth2 matrix + CloudWatch logs + HPA verification
	bash scripts/test.sh

load-test:     ## sustained load to demonstrate HPA scale-out
	bash scripts/load-test.sh

down:          ## tear everything down
	bash scripts/down.sh

validate:      ## static checks: terraform fmt/validate every env, helm lint
	terraform fmt -check -recursive terraform
	for env in local stg prod bootstrap; do \
		terraform -chdir=terraform/envs/$$env init -backend=false -input=false >/dev/null && \
		terraform -chdir=terraform/envs/$$env validate || exit 1; \
	done
	helm lint kubernetes/weather-api -f kubernetes/weather-api/values.yaml
