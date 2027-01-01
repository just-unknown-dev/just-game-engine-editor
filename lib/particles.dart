/// 3-D particle effects in the editor: the editor's own module for them
/// ([BuiltInParticlesModule], which `JustGameEditorPlugin` brings itself
/// for a game with 3-D graphics), with its effect window and presets.
library;

export 'src/particles/particles.dart'
    show BuiltInParticlesModule, ParticlePreset;
