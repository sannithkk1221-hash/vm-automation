pipeline {
    agent { label 'njdc-windows' }

    parameters {
        string(name: 'ANSIBLE_HOST', defaultValue: '10.0.0.10', description: 'IP/hostname of Ansible server')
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
                // Jenkins credential: "Username with password", ID = ansible-server-userpass
                withCredentials([usernamePassword(credentialsId: 'ansible-server-userpass',
                                                  usernameVariable: 'SSH_USER',
                                                  passwordVariable: 'SSH_PASS')]) {
                    dir('terraform') {
                        script {
                            def action = params.TF_ACTION
                            def flags  = (action == 'plan') ? '' : '-auto-approve'
                            // Single-quoted on purpose: the secret is read from the environment by cmd,
                            // not interpolated by Groovy.
                            bat """
                                @echo off
                                set "TF_VAR_ansible_user=%SSH_USER%"
                                set "TF_VAR_ssh_password=%SSH_PASS%"
                                set "TF_VAR_ansible_host=${params.ANSIBLE_HOST}"
                                terraform ${action} ${flags} -no-color
                            """.stripIndent()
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
