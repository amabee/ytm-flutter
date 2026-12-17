import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'listening_room.dart';
import 'music_theme.dart';

class ListeningRoomView extends StatefulWidget {
  const ListeningRoomView({
    super.key,
    required this.room,
    required this.onBack,
  });

  final ListeningRoom room;
  final VoidCallback onBack;

  @override
  State<ListeningRoomView> createState() => _ListeningRoomViewState();
}

class _ListeningRoomViewState extends State<ListeningRoomView> {
  final _name = TextEditingController();
  final _code = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    return ListenableBuilder(
      listenable: room,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
        children: [
          Row(
            children: [
              BackButton(onPressed: widget.onBack),
              Text(
                'Listen together',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (!room.connected) ...[
            const Text(
              'Start a room or join one with a code. Everyone hears the host’s playback.',
            ),
            const SizedBox(height: 8),
            const Text(
              'Your display name, queue and play state are shared through the Jam relay.',
              style: TextStyle(color: muted),
            ),
            const SizedBox(height: 18),
            TextField(
              controller: _name,
              maxLength: 32,
              decoration: const InputDecoration(labelText: 'Display name'),
            ),
            FilledButton.icon(
              onPressed: room.joining
                  ? null
                  : () => room.connect(name: _name.text),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Start a room'),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _code,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(labelText: 'Room code'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: room.joining
                  ? null
                  : () => room.connect(name: _name.text, roomCode: _code.text),
              child: const Text('Join room'),
            ),
            if (room.joining) const LinearProgressIndicator(),
          ] else ...[
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                room.code ?? '',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              subtitle: Text(
                room.hosting ? 'You’re hosting' : 'Following the host',
              ),
              trailing: IconButton(
                tooltip: 'Copy room code',
                onPressed: () =>
                    Clipboard.setData(ClipboardData(text: room.code ?? '')),
                icon: const Icon(Icons.copy_rounded),
              ),
            ),
            const SizedBox(height: 10),
            Text('Listeners', style: Theme.of(context).textTheme.titleLarge),
            for (final name in room.members)
              ListTile(
                dense: true,
                leading: const Icon(Icons.person_outline_rounded),
                title: Text(name),
              ),
            const SizedBox(height: 10),
            if (room.guest && room.canAdd)
              const Text(
                'Use Add to queue in Explore to send a song to the host.',
                style: TextStyle(color: muted),
              ),
            if (room.roomQueue.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('Room queue', style: Theme.of(context).textTheme.titleLarge),
              for (final track in room.roomQueue)
                TrackRow(
                  title: track.title,
                  artist: track.artist,
                  leading: MusicArtwork(uri: track.artwork, size: 44),
                  onTap: room.hosting
                      ? () => room.player.playTrack(track)
                      : null,
                ),
            ],
            const SizedBox(height: 14),
            OutlinedButton(
              onPressed: room.leave,
              child: const Text('Leave room'),
            ),
            if (room.hosting)
              TextButton(
                onPressed: () => room.leave(end: true),
                child: const Text('End room'),
              ),
          ],
          if (room.status case final status?)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                status,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    );
  }
}
