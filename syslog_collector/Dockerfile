ARG BUILD_FROM
FROM ${BUILD_FROM}

# imudp and imtcp ship inside the main Alpine rsyslog package - no separate
# module packages are needed. tzdata is already present in the HA base image.
RUN apk add --no-cache rsyslog

COPY rsyslog.conf /etc/rsyslog.conf
COPY run.sh /run.sh
RUN chmod a+x /run.sh

CMD [ "/run.sh" ]
