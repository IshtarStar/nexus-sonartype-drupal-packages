FROM composer:2.10.2
RUN install-php-extensions gd
COPY --chmod=755 test-composer.sh /usr/local/bin/test-composer
COPY --chmod=755 test-drupal.sh /usr/local/bin/test-drupal
ENTRYPOINT ["/usr/local/bin/test-composer"]
