import 'package:material_ui/material_ui.dart';
import 'package:nobodywho/nobodywho.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'package:llm_bench/ui/home_screen.dart';
import 'package:llm_bench/ui/scores/scores_window.dart';

void main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  // Windows opened with desktop_multi_window start with
  // ['multi_window', <windowId>, <argument>].
  if (args.firstOrNull == 'multi_window' &&
      args.length >= 3 &&
      args[2] == scoresWindowArgument) {
    runApp(const ScoresApp());

    return;
  }

  await NobodyWho.init();

  runApp(const BenchApp());
}

class BenchApp extends StatelessWidget {
  const BenchApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ShadApp(
      title: 'LLM Bench',
      debugShowCheckedModeBanner: false,
      theme: ShadThemeData(
        brightness: Brightness.light,
        colorScheme: const ShadZincColorScheme.light(),
      ),
      darkTheme: ShadThemeData(
        brightness: Brightness.dark,
        colorScheme: const ShadZincColorScheme.dark(),
      ),
      home: const HomeScreen(),
    );
  }
}
