#!/usr/bin/env bash
# Build the CV, copy it to Documents/, and serve the site locally (macOS).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

# Prefer a modern Ruby (Homebrew, rbenv, asdf, chruby) over macOS's system Ruby 2.6,
# which is too old for Jekyll 4.4 and Bundler 4.
for dir in /opt/homebrew/opt/ruby/bin /usr/local/opt/ruby/bin "$HOME/.rbenv/shims" "$HOME/.asdf/shims"; do
  [ -d "$dir" ] && PATH="$dir:$PATH"
done
GEM_BIN="$(ruby -e 'print Gem.bindir' 2>/dev/null || true)"
[ -n "$GEM_BIN" ] && PATH="$GEM_BIN:$PATH"
# TeX (TinyTeX / MacTeX)
for dir in "$HOME/Library/TinyTeX/bin/universal-darwin" /Library/TeX/texbin; do
  [ -d "$dir" ] && PATH="$PATH:$dir"
done
export PATH

if ! ruby -e 'exit(Gem::Version.new(RUBY_VERSION) >= Gem::Version.new("3.0") ? 0 : 1)'; then
  echo "Ruby $(ruby -e 'print RUBY_VERSION') is too old. Install a newer one, e.g.:"
  echo "  brew install ruby"
  exit 1
fi

fail() {
  echo
  echo "Failed to generate the CV. The local website was not started."
  exit 1
}

(
  cd "$ROOT/_cv"
  ruby build_cv.rb
  lualatex -interaction=nonstopmode -halt-on-error main.tex
) || fail

cp -f "$ROOT/_cv/main.pdf" "$ROOT/Documents/Curriculum_Vitae.pdf" || fail

echo
echo "CV generated: _cv/main.pdf"
echo "Public CV updated: Documents/Curriculum_Vitae.pdf"
echo "Starting Jekyll at http://localhost:4000/"
echo "Press Ctrl+C to stop the local server."
echo

bundle check >/dev/null 2>&1 || bundle install

# The tainted? shim keeps Liquid 4 working on Ruby >= 3.2.
exec ruby -e "class Object; def tainted?; false; end; end; require 'bundler'; Bundler.setup; spec=Gem.loaded_specs['jekyll']; load File.join(spec.full_gem_path, 'exe', 'jekyll')" serve --livereload
