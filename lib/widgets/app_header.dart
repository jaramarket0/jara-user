import 'package:flutter/material.dart';
import 'package:flutter_svg/svg.dart';

class AppHeader extends StatelessWidget {
  final String title;
  final VoidCallback? onBackPressed;
  final bool showSearch;

  const AppHeader({
    Key? key,
    required this.title,
    this.onBackPressed,
    this.showSearch = true,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          if (onBackPressed != null)
            IconButton(
              icon: const Icon(Icons.close),
              onPressed: onBackPressed,
            ),
          // Takes whatever the buttons leave; a long title used to push the
          // bag icon 34px off narrow screens.
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          if (showSearch)
            IconButton(
              icon: SvgPicture.asset('assets/images/bag.svg'),
              onPressed: () {
                // Implement search
              },
            ),
        ],
      ),
    );
  }
}

