const strings = {
  get(key) {
    return key;
  },
};

function renderActions() {
  return {
    save: strings.get('action.save'),
    cancel: strings.get('action.cancel'),
  };
}

// A comment mentioning a UI label should not be scanned as a hardcoded literal.
renderActions();
