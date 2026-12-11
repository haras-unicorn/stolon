{ self, ... }:

{
  # The book, which the docs workflow publishes.
  self.overlays.overlays.docs = {
    flake = true;
    value = final: _prev: {
      docs = final.harasPackages.mkMdbook {
        name = "stolon-docs";
        src = self.outPath;
      };
    };
  };
}
