import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/utils/course_code.dart';
import '../../models/community_model.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/campus_provider.dart';
import '../../widgets/live_community_avatar.dart';

class CommunityScreen extends StatefulWidget {
  const CommunityScreen({super.key});

  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen> {
  bool _isWatching = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    if (!_isWatching) {
      final user = context.read<AuthProvider>().currentUser;

      _isWatching = true;

      if (user != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;

          context.read<CampusProvider>().watchCommunityForUser(user);
        });
      }
    }
  }

  String _displayRole(String value) {
    final role = value.trim().toLowerCase();
    if (role == 'cr' || role.contains('class representative')) {
      return 'Class Representative (CR)';
    }
    if (role == 'programcoordinator' || role == 'program_coordinator') {
      return 'Program Coordinator';
    }
    if (role == 'superadmin' || role == 'super_admin') return 'Super Admin';
    if (role == 'student') return 'Student';
    if (role == 'teacher') return 'Teacher';
    if (role == 'department admin') return 'Program Coordinator';
    return value.trim().isEmpty ? 'Member' : value.trim();
  }

  bool _canManagePost(CommunityPost post, UserModel user) {
    if (post.authorId == user.uid) return true;

    if (user.role == UserRole.superAdmin) return true;

    if (user.role == UserRole.programCoordinator &&
        post.authorDepartment == user.department) {
      return true;
    }

    return false;
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;

    if (user == null) {
      return const Scaffold(
        body: Center(
          child: Text('Please log in to access Community.'),
        ),
      );
    }

    final campus = context.watch<CampusProvider>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Community'),
        centerTitle: false,
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'community_create_post_fab',
        onPressed: () => _showCreatePostDialog(user),
        icon: const Icon(Icons.add),
        label: const Text('Create Post'),
      ),
      body: campus.communityPosts.isEmpty
          ? _buildEmptyState()
          : RefreshIndicator(
              onRefresh: () async {
                context.read<CampusProvider>().watchCommunityForUser(user);
              },
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
                itemCount: campus.communityPosts.length,
                itemBuilder: (context, index) {
                  final post = campus.communityPosts[index];
                  return _buildPostCard(post, user);
                },
              ),
            ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.groups_outlined,
              size: 72,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 16),
            const Text(
              'No posts yet',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Be the first to share something with your campus community.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPostCard(CommunityPost post, UserModel user) {
    final canManage = _canManagePost(post, user);
    final isLiked = post.isLikedBy(user.uid);
    final isAnnouncement = post.isAnnouncement;
    final colorScheme = Theme.of(context).colorScheme;

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      elevation: 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LiveCommunityAvatar(
                  userId: post.authorId,
                  fallbackPhotoPath: post.authorPhotoUrl,
                  fallbackName: post.authorName,
                  radius: 21,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        post.authorName,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${_displayRole(post.authorRole)} · ${post.timestamp}',
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      if (post.authorDepartment.isNotEmpty)
                        Text(
                          post.authorDepartment,
                          style: TextStyle(
                            fontSize: 12,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                if (canManage)
                  PopupMenuButton<String>(
                    onSelected: (value) {
                      if (value == 'edit') {
                        _showEditPostDialog(post);
                      } else if (value == 'delete') {
                        _confirmDelete(post);
                      }
                    },
                    itemBuilder: (context) => const [
                      PopupMenuItem(
                        value: 'edit',
                        child: Row(
                          children: [
                            Icon(Icons.edit_outlined),
                            SizedBox(width: 8),
                            Text('Edit'),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Row(
                          children: [
                            Icon(
                              Icons.delete_outline,
                              color: Colors.red,
                            ),
                            SizedBox(width: 8),
                            Text(
                              'Delete',
                              style: TextStyle(color: Colors.red),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _typeChip(
                  isAnnouncement ? 'Announcement' : 'General Post',
                  isAnnouncement
                      ? colorScheme.primaryContainer
                      : colorScheme.secondaryContainer,
                ),
                if (post.isPinned)
                  _typeChip(
                    'Pinned',
                    colorScheme.tertiaryContainer,
                  ),
                if (post.courseCode.isNotEmpty)
                  _typeChip(
                    normalizeCourseCode(post.courseCode),
                    colorScheme.surfaceContainerHighest,
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              post.content,
              style: const TextStyle(
                fontSize: 15,
                height: 1.5,
              ),
            ),
            if (post.tags.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: post.tags.map((tag) {
                  return Text(
                    '#$tag',
                    style: TextStyle(
                      color: colorScheme.primary,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  );
                }).toList(),
              ),
            ],
            const Divider(height: 24),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () => _toggleLike(post, user),
                  icon: Icon(
                    isLiked ? Icons.favorite : Icons.favorite_border,
                    color: isLiked ? Colors.red : null,
                  ),
                  label: Text('${post.likes} Likes'),
                ),
                const SizedBox(width: 12),
                TextButton.icon(
                  onPressed: () => _showComments(post, user),
                  icon: const Icon(Icons.chat_bubble_outline),
                  label: Text('${post.commentsCount} Comments'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _typeChip(String label, Color backgroundColor) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 5,
      ),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Future<void> _toggleLike(
    CommunityPost post,
    UserModel user,
  ) async {
    try {
      await context.read<CampusProvider>().toggleCommunityLike(
            postId: post.id,
            userId: user.uid,
          );
    } catch (e) {
      if (!mounted) return;
      _showMessage('Could not update like: $e');
    }
  }

  // CREATE POST
  Future<void> _showCreatePostDialog(UserModel user) async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _CreatePostDialog(user: user),
    );

    if (result == null || !mounted) return;

    try {
      await context.read<CampusProvider>().addCommunityPost(
            authorId: user.uid,
            authorName: user.name,
            authorRole: user.role.nameString,
            authorDepartment: user.department,
            authorPhotoUrl: user.photoUrl ?? '',
            content: result['content'] as String,
            tags: List<String>.from(result['tags'] as List),
            isAnnouncement: result['isAnnouncement'] as bool,
            courseCode: result['courseCode'] as String,
          );

      if (!mounted) return;
      _showMessage('Post published successfully.');
    } catch (e) {
      if (!mounted) return;
      _showMessage('Could not publish post: $e');
    }
  }

  // EDIT POST
  Future<void> _showEditPostDialog(CommunityPost post) async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _EditPostDialog(post: post),
    );

    if (result == null || !mounted) return;

    try {
      await context.read<CampusProvider>().editCommunityPost(
            postId: post.id,
            content: result['content'] as String,
            tags: List<String>.from(result['tags'] as List),
          );

      if (!mounted) return;
      _showMessage('Post updated successfully.');
    } catch (e) {
      if (!mounted) return;
      _showMessage('Could not update post: $e');
    }
  }

  // DELETE POST
  Future<void> _confirmDelete(CommunityPost post) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Post?'),
        content: const Text(
          'Are you sure you want to delete this post? '
          'This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () {
              FocusManager.instance.primaryFocus?.unfocus();
              Navigator.of(dialogContext).pop(false);
            },
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              FocusManager.instance.primaryFocus?.unfocus();
              Navigator.of(dialogContext).pop(true);
            },
            child: const Text(
              'Delete',
              style: TextStyle(color: Colors.red),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      await context.read<CampusProvider>().deleteCommunityPost(post.id);

      if (!mounted) return;
      _showMessage('Post deleted successfully.');
    } catch (e) {
      if (!mounted) return;
      _showMessage('Could not delete post: $e');
    }
  }

  // COMMENTS
  Future<void> _showComments(
    CommunityPost post,
    UserModel user,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _CommentsSheet(
        post: post,
        user: user,
      ),
    );
  }

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }
}

// ======================================================
// CREATE POST DIALOG
// ======================================================

class _CreatePostDialog extends StatefulWidget {
  final UserModel user;

  const _CreatePostDialog({
    required this.user,
  });

  @override
  State<_CreatePostDialog> createState() => _CreatePostDialogState();
}

class _CreatePostDialogState extends State<_CreatePostDialog> {
  final _contentController = TextEditingController();
  final _tagsController = TextEditingController();
  final _courseController = TextEditingController();

  bool _isAnnouncement = false;

  @override
  void dispose() {
    _contentController.dispose();
    _tagsController.dispose();
    _courseController.dispose();
    super.dispose();
  }

  void _cancel() {
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.of(context).pop();
  }

  void _publish() {
    final content = _contentController.text.trim();

    if (content.isEmpty) return;

    final result = <String, dynamic>{
      'content': content,
      'tags': _tagsController.text
          .split(',')
          .map((tag) => tag.trim())
          .where((tag) => tag.isNotEmpty)
          .toList(),
      'isAnnouncement': _isAnnouncement,
      'courseCode': _courseController.text.trim(),
    };

    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final canAnnounce = widget.user.role == UserRole.cr ||
        widget.user.role == UserRole.teacher ||
        widget.user.role == UserRole.programCoordinator ||
        widget.user.role == UserRole.superAdmin;

    return AlertDialog(
      title: const Text('Create Post'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _contentController,
              maxLines: 5,
              decoration: const InputDecoration(
                labelText: 'Write something...',
                hintText: 'Share with your campus community',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _tagsController,
              decoration: const InputDecoration(
                labelText: 'Tags (comma separated)',
                hintText: 'exam, cse, notice',
                border: OutlineInputBorder(),
              ),
            ),
            if (canAnnounce) ...[
              const SizedBox(height: 12),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _isAnnouncement,
                title: const Text('Department Announcement'),
                subtitle: const Text(
                  'Visible to users in your department',
                ),
                controlAffinity: ListTileControlAffinity.leading,
                onChanged: (value) {
                  if (_isAnnouncement && !(value ?? false)) {
                    FocusManager.instance.primaryFocus?.unfocus();
                  }

                  setState(() {
                    _isAnnouncement = value ?? false;
                  });
                },
              ),
              if (_isAnnouncement)
                TextField(
                  controller: _courseController,
                  decoration: const InputDecoration(
                    labelText: 'Course Code (optional)',
                    hintText: 'e.g. CSE 328',
                    border: OutlineInputBorder(),
                  ),
                ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _cancel,
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _publish,
          child: const Text('Publish'),
        ),
      ],
    );
  }
}

// ======================================================
// EDIT POST DIALOG
// ======================================================

class _EditPostDialog extends StatefulWidget {
  final CommunityPost post;

  const _EditPostDialog({
    required this.post,
  });

  @override
  State<_EditPostDialog> createState() => _EditPostDialogState();
}

class _EditPostDialogState extends State<_EditPostDialog> {
  late final TextEditingController _contentController;
  late final TextEditingController _tagsController;

  @override
  void initState() {
    super.initState();

    _contentController = TextEditingController(
      text: widget.post.content,
    );

    _tagsController = TextEditingController(
      text: widget.post.tags.join(', '),
    );
  }

  @override
  void dispose() {
    _contentController.dispose();
    _tagsController.dispose();
    super.dispose();
  }

  void _cancel() {
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.of(context).pop();
  }

  void _save() {
    final content = _contentController.text.trim();

    if (content.isEmpty) return;

    final result = <String, dynamic>{
      'content': content,
      'tags': _tagsController.text
          .split(',')
          .map((tag) => tag.trim())
          .where((tag) => tag.isNotEmpty)
          .toList(),
    };

    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Edit Post'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _contentController,
              maxLines: 5,
              decoration: const InputDecoration(
                labelText: 'Post content',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _tagsController,
              decoration: const InputDecoration(
                labelText: 'Tags (comma separated)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _cancel,
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _save,
          child: const Text('Save Changes'),
        ),
      ],
    );
  }
}

// ======================================================
// COMMENTS BOTTOM SHEET
// ======================================================

class _CommentsSheet extends StatefulWidget {
  final CommunityPost post;
  final UserModel user;

  const _CommentsSheet({
    required this.post,
    required this.user,
  });

  @override
  State<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<_CommentsSheet> {
  final _commentController = TextEditingController();

  late Stream<QuerySnapshot<Map<String, dynamic>>> _commentsStream;

  bool _streamInitialized = false;
  bool _isSending = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    if (!_streamInitialized) {
      _commentsStream = context
          .read<CampusProvider>()
          .communityCommentsStream(widget.post.id);

      _streamInitialized = true;
    }
  }

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _sendComment() async {
    final content = _commentController.text.trim();

    if (content.isEmpty || _isSending) return;

    setState(() {
      _isSending = true;
    });

    try {
      await context.read<CampusProvider>().addCommunityComment(
            postId: widget.post.id,
            userId: widget.user.uid,
            userName: widget.user.name,
            userRole: widget.user.role.nameString,
            authorPhotoUrl: widget.user.photoUrl ?? '',
            content: content,
          );

      if (!mounted) return;

      _commentController.clear();
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not add comment: $e'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isSending = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 8,
        bottom: bottomInset + 16,
      ),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.65,
        child: Column(
          children: [
            const Text(
              'Comments',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: _commentsStream,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return const Center(
                      child: Text('Could not load comments.'),
                    );
                  }

                  if (snapshot.connectionState == ConnectionState.waiting &&
                      !snapshot.hasData) {
                    return const Center(
                      child: CircularProgressIndicator(),
                    );
                  }

                  final comments = snapshot.data?.docs ?? [];

                  if (comments.isEmpty) {
                    return const Center(
                      child: Text('No comments yet.'),
                    );
                  }

                  return ListView.builder(
                    itemCount: comments.length,
                    itemBuilder: (context, index) {
                      final data = comments[index].data();

                      return ListTile(
                        leading: LiveCommunityAvatar(
                          userId: data['authorId'] as String? ?? '',
                          fallbackPhotoPath:
                              data['authorPhotoUrl'] as String? ?? '',
                          fallbackName: data['authorName'] as String? ?? 'User',
                          radius: 18,
                        ),
                        title: Text(data['authorName'] ?? 'User'),
                        subtitle: Text(data['content'] ?? ''),
                      );
                    },
                  );
                },
              ),
            ),
            const Divider(),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _commentController,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      hintText: 'Write a comment...',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: _isSending ? null : _sendComment,
                  icon: _isSending
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                          ),
                        )
                      : const Icon(Icons.send),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
