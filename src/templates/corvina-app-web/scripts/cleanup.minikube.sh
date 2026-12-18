#!/bin/bash

. $(dirname $0)/common.sh

cd $(dirname $0)/../helm-charts
helmfile -e minikube destroy
kubectl --context corvina-minikube delete ns corvina-app-${app_name}
