import 'dart:math';
import 'package:flame/collisions.dart';
import 'package:flame/events.dart';
import 'package:flame/flame.dart';
import 'package:flame/game.dart';
import 'package:flame/components.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flame_audio/flame_audio.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Flame.device.setPortrait();
  final shapeGame = GameTemplate();
  runApp(GameWidget(
    game: shapeGame,
    overlayBuilderMap: {
      'gameOver': (context, game) {
        final g = game as GameTemplate;
        return GameOverOverlay(
          hitsReceived: g.hitsReceived,
          points: g.playerPoints,
        );
      },
    },
  ));
}

// ─── Game Controller ────────────────────────────────────────────────────────

class GameTemplate extends FlameGame
    with HasKeyboardHandlerComponents, HasCollisionDetection {
  late Ship shipPlayer;

  int playerPoints  = 100;
  int hitsReceived  = 0;
  int totalAttempts = 30; // 10 intentos × 3 cuadrados
  bool gameOver     = false;

  @override
  Future<void> onLoad() async {
    super.onLoad();

    shipPlayer = Ship(await loadSprite('triangle.png'));
    add(shipPlayer);

    for (int i = 0; i < 3; i++) {
      add(Square(await loadSprite('square.png'), i));
    }

    add(HudDisplay());

    await FlameAudio.audioCache.load('ball.wav');
    await FlameAudio.audioCache.load('explosion.wav');
  }

  void registerHit() {
    if (gameOver) return;
    hitsReceived++;
    playerPoints = (playerPoints - 20).clamp(0, 100);
    _checkGameOver();
  }

  void registerAttempt() {
    if (gameOver) return;
    totalAttempts--;
    _checkGameOver();
  }

  void _checkGameOver() {
    if (gameOver) return;
    if (hitsReceived > 5 || totalAttempts <= 0) {
      gameOver = true;
      overlays.add('gameOver');
    }
  }
}

// ─── Triangle (Ship) ─────────────────────────────────────────────────────────

class Ship extends SpriteComponent
    with HasGameReference<GameTemplate>, CollisionCallbacks {

  static const double _velocity = 400;
  final Set<LogicalKeyboardKey> _held = {};
  double _soundCooldown = 0;

  Ship(Sprite sprite) {
    debugMode = true;
    this.sprite = sprite;
    size   = Vector2(50, 50);
    anchor = Anchor.center;
    add(RectangleHitbox());
    add(KeyboardListenerComponent(
      keyDown: {
        LogicalKeyboardKey.keyA:       (_) => _held.add(LogicalKeyboardKey.keyA),
        LogicalKeyboardKey.keyD:       (_) => _held.add(LogicalKeyboardKey.keyD),
        LogicalKeyboardKey.keyW:       (_) => _held.add(LogicalKeyboardKey.keyW),
        LogicalKeyboardKey.keyS:       (_) => _held.add(LogicalKeyboardKey.keyS),
        LogicalKeyboardKey.arrowLeft:  (_) => _held.add(LogicalKeyboardKey.arrowLeft),
        LogicalKeyboardKey.arrowRight: (_) => _held.add(LogicalKeyboardKey.arrowRight),
        LogicalKeyboardKey.arrowUp:    (_) => _held.add(LogicalKeyboardKey.arrowUp),
        LogicalKeyboardKey.arrowDown:  (_) => _held.add(LogicalKeyboardKey.arrowDown),
      },
      keyUp: {
        LogicalKeyboardKey.keyA:       (_) => _held.remove(LogicalKeyboardKey.keyA),
        LogicalKeyboardKey.keyD:       (_) => _held.remove(LogicalKeyboardKey.keyD),
        LogicalKeyboardKey.keyW:       (_) => _held.remove(LogicalKeyboardKey.keyW),
        LogicalKeyboardKey.keyS:       (_) => _held.remove(LogicalKeyboardKey.keyS),
        LogicalKeyboardKey.arrowLeft:  (_) => _held.remove(LogicalKeyboardKey.arrowLeft),
        LogicalKeyboardKey.arrowRight: (_) => _held.remove(LogicalKeyboardKey.arrowRight),
        LogicalKeyboardKey.arrowUp:    (_) => _held.remove(LogicalKeyboardKey.arrowUp),
        LogicalKeyboardKey.arrowDown:  (_) => _held.remove(LogicalKeyboardKey.arrowDown),
      },
    ));
  }

  @override
  void onMount() {
    super.onMount();
    // Req 1: posición inicial a mitad de pantalla
    position = Vector2(game.size.x / 2, game.size.y / 2);
  }

  @override
  void update(double dt) {
    super.update(dt);
    if (game.gameOver) return;

    double dx = 0, dy = 0;

    // Req 2: movimiento arriba/abajo + izquierda/derecha (WASD y flechas)
    if (_held.contains(LogicalKeyboardKey.keyA) ||
        _held.contains(LogicalKeyboardKey.arrowLeft))  dx -= _velocity * dt;
    if (_held.contains(LogicalKeyboardKey.keyD) ||
        _held.contains(LogicalKeyboardKey.arrowRight)) dx += _velocity * dt;
    if (_held.contains(LogicalKeyboardKey.keyW) ||
        _held.contains(LogicalKeyboardKey.arrowUp))    dy -= _velocity * dt;
    if (_held.contains(LogicalKeyboardKey.keyS) ||
        _held.contains(LogicalKeyboardKey.arrowDown))  dy += _velocity * dt;

    if (dx != 0 || dy != 0) {
      position.x = (position.x + dx).clamp(width / 2,  game.size.x - width / 2);
      position.y = (position.y + dy).clamp(height / 2, game.size.y - height / 2);
      _soundCooldown -= dt;
      if (_soundCooldown <= 0) {
        FlameAudio.play('ball.wav');
        _soundCooldown = 0.15;
      }
    }
  }
}

// ─── Square (Enemy) ──────────────────────────────────────────────────────────

class Square extends SpriteComponent
    with HasGameReference<GameTemplate>, CollisionCallbacks {

  final Random _rng   = Random();
  final int    _index;
  double _velocity    = 0;
  bool   _collided    = false;
  bool   _firstRun    = true; // primera corrida no consume intento

  Square(Sprite sprite, this._index) {
    debugMode = true;
    this.sprite = sprite;
    size   = Vector2(50, 50);
    anchor = Anchor.topLeft;
    add(RectangleHitbox());
  }

  @override
  void onMount() {
    super.onMount();
    // Req 4: velocidad aleatoria al iniciar (80–300 px/s)
    _velocity = _randomVelocity();
    // Req 3: 3 cuadrados escalonados por encima de la pantalla
    position = Vector2(
      _rng.nextDouble() * (game.size.x - size.x),
      -_index * (game.size.y / 4 + 60),
    );
  }

  double _randomVelocity() => 80 + _rng.nextDouble() * 220;

  void _resetToTop() {
    // Req 4: nueva velocidad aleatoria en cada ciclo
    _velocity = _randomVelocity();
    position  = Vector2(
      _rng.nextDouble() * (game.size.x - size.x),
      -size.y,
    );
  }

  @override
  void onCollision(Set<Vector2> intersectionPoints, PositionComponent other) {
    super.onCollision(intersectionPoints, other);
    if (other is Ship && !_collided) {
      _collided = true;
    }
  }

  @override
  void update(double dt) {
    super.update(dt);
    if (game.gameOver) return;

    // Colisión con el triángulo
    if (_collided) {
      FlameAudio.play('explosion.wav');
      game.registerHit();       // Req 6: -20 puntos
      _collided   = false;
      if (!_firstRun) game.registerAttempt(); // Req 7: -1 intento
      _firstRun   = false;
      if (!game.gameOver) _resetToTop();
      return;
    }

    position.y += _velocity * dt;

    // Cuadrado llega al fondo → reinicia ciclo
    if (position.y >= game.size.y) {
      if (!_firstRun) game.registerAttempt(); // Req 7: -1 intento
      _firstRun = false;
      if (!game.gameOver) _resetToTop();
    }
  }
}

// ─── HUD (marcador en pantalla) ──────────────────────────────────────────────

class HudDisplay extends PositionComponent
    with HasGameReference<GameTemplate> {

  late TextComponent _pointsText;
  late TextComponent _hitsText;
  late TextComponent _attemptsText;

  static const _style = TextStyle(
    color: Colors.white,
    fontSize: 18,
    fontWeight: FontWeight.bold,
    shadows: [Shadow(color: Colors.black, blurRadius: 4)],
  );

  @override
  Future<void> onLoad() async {
    final paint = TextPaint(style: _style);
    _pointsText   = TextComponent(text: 'Puntos: 100',   textRenderer: paint, position: Vector2(10, 10));
    _hitsText     = TextComponent(text: 'Golpes: 0',     textRenderer: paint, position: Vector2(10, 34));
    _attemptsText = TextComponent(text: 'Intentos: 30',  textRenderer: paint, position: Vector2(10, 58));
    addAll([_pointsText, _hitsText, _attemptsText]);
  }

  @override
  void update(double dt) {
    super.update(dt);
    _pointsText.text   = 'Puntos: ${game.playerPoints}';
    _hitsText.text     = 'Golpes: ${game.hitsReceived}';
    _attemptsText.text = 'Intentos: ${game.totalAttempts}';
  }
}

// ─── Pantalla de Estadísticas (Game Over) ─────────────────────────────────────

class GameOverOverlay extends StatelessWidget {
  final int hitsReceived;
  final int points;

  const GameOverOverlay({
    super.key,
    required this.hitsReceived,
    required this.points,
  });

  // Req 9c: estado según puntos restantes
  String _getStatus() {
    if (points >= 100) return 'Perfecto!';
    if (points >= 80)  return 'Excelente!';
    if (points >= 60)  return 'Muy Bueno';
    if (points >= 40)  return 'Regular';
    if (points >= 20)  return 'Malo';
    return 'Pésimo';
  }

  Color _getStatusColor() {
    if (points >= 80) return Colors.greenAccent;
    if (points >= 40) return Colors.yellow;
    return Colors.redAccent;
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        padding: const EdgeInsets.all(32),
        margin:  const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: Colors.black87,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white54, width: 2),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'JUEGO TERMINADO',
              style: TextStyle(
                color: Colors.redAccent,
                fontSize: 26,
                fontWeight: FontWeight.bold,
                letterSpacing: 2,
              ),
            ),
            const Divider(color: Colors.white30, height: 32),
            // Req 9a: golpes recibidos
            _statRow('Golpes recibidos:', '$hitsReceived', Colors.white),
            const SizedBox(height: 12),
            // Req 9b: puntos restantes
            _statRow('Puntos restantes:', '$points', Colors.white),
            const SizedBox(height: 12),
            // Req 9c: estado
            _statRow('Estado:', _getStatus(), _getStatusColor()),
          ],
        ),
      ),
    );
  }

  Widget _statRow(String label, String value, Color valueColor) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 18)),
        const SizedBox(width: 16),
        Text(
          value,
          style: TextStyle(
            color: valueColor,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }
}
