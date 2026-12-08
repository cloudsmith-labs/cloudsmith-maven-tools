#!/usr/bin/env bash
# Point the user configuration of Maven, Gradle and sbt at the Cloudsmith repository in
# REPOSITORY_URL. The integration tests run their builds with their own settings, Gradle user
# home and sbt global base, so these files apply to the outer builds only.
set -euo pipefail

token="$(cloudsmith credential-helper generic | jq -r .password)"
echo "::add-mask::${token}"
umask 077

mkdir -p "${HOME}/.m2"
cat > "${HOME}/.m2/settings.xml" <<EOF
<settings>
  <mirrors>
    <mirror>
      <id>cloudsmith</id>
      <mirrorOf>*</mirrorOf>
      <url>${REPOSITORY_URL}</url>
    </mirror>
  </mirrors>
  <servers>
    <server>
      <id>cloudsmith</id>
      <username>token</username>
      <password>${token}</password>
    </server>
  </servers>
</settings>
EOF

mkdir -p "${HOME}/.gradle/init.d"
cat > "${HOME}/.gradle/init.d/cloudsmith-dependencies.gradle" <<EOF
def useCloudsmith = { RepositoryHandler repositories ->
    repositories.withType(MavenArtifactRepository).configureEach { repository ->
        repository.url = '${REPOSITORY_URL}'
        repository.credentials { credentials ->
            credentials.username = 'token'
            credentials.password = '${token}'
        }
    }
}

beforeSettings { settings ->
    settings.pluginManagement.repositories.maven { repository -> repository.name = 'cloudsmith' }
    useCloudsmith(settings.pluginManagement.repositories)
    useCloudsmith(settings.dependencyResolutionManagement.repositories)
}

allprojects {
    useCloudsmith(buildscript.repositories)
    useCloudsmith(repositories)
}
EOF

# The integration tests clear SBT_OPTS, so their builds do not read this file.
repositories="${RUNNER_TEMP}/sbt-repositories"
cat > "${repositories}" <<EOF
[repositories]
  local
  cloudsmith: ${REPOSITORY_URL}
EOF

host="${REPOSITORY_URL#https://}"
host="${host%%/*}"

# The sbt launcher reads the Coursier credentials file. The build reads the credentials setting
# of the global settings and of the global plugins. An empty realm matches every realm.
mkdir -p "${HOME}/.config/coursier" "${HOME}/.sbt/1.0/plugins"
cat > "${HOME}/.config/coursier/credentials.properties" <<EOF
cloudsmith.host=${host}
cloudsmith.username=token
cloudsmith.password=${token}
EOF
for file in "${HOME}/.sbt/1.0/cloudsmith-credentials.sbt" "${HOME}/.sbt/1.0/plugins/cloudsmith-credentials.sbt"; do
  printf 'credentials += Credentials("", "%s", "token", "%s")\n' "${host}" "${token}" > "${file}"
done
echo "SBT_OPTS=-Dsbt.override.build.repos=true -Dsbt.repository.config=${repositories}" >> "${GITHUB_ENV}"
