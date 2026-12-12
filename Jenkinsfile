pipeline {
    agent { label 'njdc-windows' }

    parameters {
        string(name: 'ANSIBLE_HOST', defaultValue: '10.0.0.10', description: 'IP/hostname of Ansible server')
        string(name: 'ANSIBLE_USER', defaultValue: 'ansible', description: 'SSH user on Ansible server')
        choice(name: 'TF_ACTION', choices: ['apply', 'plan', 'destroy'], description: 'Terraform action')
    }

    environment {
        TF_IN_AUTOMATION = 'true'
        TF_INPUT         = '0'
    }

    options {
        timestamps()
        timeout(time: 15, unit: 'MINUTES')
    }

    stages {
        stage('Checkout') {
            steps { checkout scm }
        }

        stage('Terraform Init') {
            steps {
                dir('terraform') {
                    bat 'terraform version'
                    bat 'terraform init -no-color'
                }
            }
        }

        stage('Terraform Validate') {
            steps {
                dir('terraform') {
                    bat 'terraform validate -no-color'
                }
            }
        }

        stage('Terraform Run') {
            steps {
                // Jenkins credential: "SSH Username with private key", ID = ansible-server-ssh
                withCredentials([sshUserPrivateKey(credentialsId: 'ansible-server-ssh',
                                                   keyFileVariable: 'SSH_KEY')]) {
                    dir('terraform') {
                        script {
                            def vars = "-var ansible_host=${params.ANSIBLE_HOST} " +
                                       "-var ansible_user=${params.ANSIBLE_USER} " +
                                       "-var \"ssh_private_key_path=%SSH_KEY%\""
                            if (params.TF_ACTION == 'plan') {
                                bat "terraform plan -no-color ${vars}"
                            } else if (params.TF_ACTION == 'destroy') {
                                bat "terraform destroy -auto-approve -no-color ${vars}"
                            } else {
                                bat "terraform apply -auto-approve -no-color ${vars}"
                            }
                        }
                    }
                }
            }
        }
    }

    post {
        success { echo 'Done - check the console above for "Hello World from Ansible!"' }
        failure { echo 'Pipeline failed - check SSH connectivity/credentials to the Ansible server.' }
    }
}
