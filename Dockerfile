FROM docker.io/library/ruby:3.4.13-bookworm
WORKDIR /app
COPY Gemfile Gemfile.lock ./
ENV BUNDLE_FROZEN=true
RUN bundle install && useradd --create-home --uid 10001 lab
COPY . .
RUN mkdir -p log tmp && chown -R lab:lab log tmp
USER lab
CMD ["bundle", "exec", "puma", "-b", "tcp://0.0.0.0:3000"]
