{{flutter_js}}
{{flutter_build_config}}

// Everything comes from this website, never from a font or code server.
_flutter.loader.load({
  config: {
    canvasKitBaseUrl: 'canvaskit/',
    fontFallbackBaseUrl: 'fonts/',
  },
  onEntrypointLoaded: async (engine) => {
    const app = await engine.initializeEngine();
    document.getElementById('loading')?.remove();
    await app.runApp();
  },
});
