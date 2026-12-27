# Sourced by the scripts that run containers: Docker, or Podman.
#   DOCKER=podman ./make-floppy.sh ...   (Podman is used anyway where there's no docker)
# Rootless Podman runs a container as you, so PODMAN_KEEPID maps you to the
# image's build user (uid 1000), whose files go to the bind-mounted directories.
DOCKER=${DOCKER:-$(command -v docker >/dev/null && echo docker || echo podman)}
PODMAN=
case $($DOCKER --version 2>/dev/null) in
  *[Pp]odman*) PODMAN=1 ;;
esac
PODMAN_KEEPID=${PODMAN:+--userns=keep-id:uid=1000,gid=1000}
