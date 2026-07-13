import 'package:flutter/material.dart';
import 'package:check_balance/models/ussd_log.dart';
import 'package:check_balance/services/ussd_service.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<UssdLog> _logs = [];
  List<UssdLog> _filteredLogs = [];
  bool _isLoading = false;
  final TextEditingController _searchController = TextEditingController();
  String _filterType = 'All'; // 'All', 'Success', 'Failed'

  @override
  void initState() {
    super.initState();
    _loadLogs();
    _searchController.addListener(_applyFilter);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadLogs() async {
    setState(() {
      _isLoading = true;
    });

    final logs = await UssdService.getLogs();

    setState(() {
      _logs = logs;
      _isLoading = false;
    });
    _applyFilter();
  }

  void _applyFilter() {
    final query = _searchController.text.toLowerCase();
    setState(() {
      _filteredLogs = _logs.where((log) {
        final matchesSearch = log.carrierName.toLowerCase().contains(query) ||
            log.ussdCode.toLowerCase().contains(query) ||
            log.message.toLowerCase().contains(query);

        if (_filterType == 'Success') {
          return matchesSearch && log.success;
        } else if (_filterType == 'Failed') {
          return matchesSearch && !log.success;
        }
        return matchesSearch;
      }).toList();
    });
  }

  Future<void> _clearLogs() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF141A2E),
        title: const Text('Clear Logs', style: TextStyle(color: Colors.white)),
        content: const Text(
          'Are you sure you want to permanently delete all recovery history?',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await UssdService.clearLogs();
      _loadLogs();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Header & Clear Action
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Recovery History',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              if (_logs.isNotEmpty)
                IconButton(
                  onPressed: _clearLogs,
                  icon: const Icon(Icons.delete_sweep, color: Colors.redAccent, size: 28),
                  tooltip: 'Clear All Logs',
                ),
            ],
          ),
        ),

        // Search & Filters Panel
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Column(
            children: [
              // Search Input
              TextField(
                controller: _searchController,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  hintText: 'Search logs (carrier, response, code)...',
                  hintStyle: const TextStyle(color: Colors.grey),
                  prefixIcon: const Icon(Icons.search, color: Colors.grey),
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.04),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
              const SizedBox(height: 12),
              // Segmented Filter Controls
              Row(
                children: [
                  _buildFilterTab('All'),
                  const SizedBox(width: 8),
                  _buildFilterTab('Success'),
                  const SizedBox(width: 8),
                  _buildFilterTab('Failed'),
                ],
              ),
            ],
          ),
        ),

        // Scrollable Log List
        Expanded(
          child: RefreshIndicator(
            onRefresh: _loadLogs,
            color: Colors.cyanAccent,
            backgroundColor: const Color(0xFF141A2E),
            child: _isLoading && _logs.isEmpty
                ? const Center(
                    child: CircularProgressIndicator(
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.cyanAccent),
                    ),
                  )
                : _filteredLogs.isEmpty
                    ? ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: [
                          SizedBox(height: MediaQuery.of(context).size.height * 0.2),
                          const Center(
                            child: Icon(Icons.history_toggle_off, size: 64, color: Colors.grey),
                          ),
                          const SizedBox(height: 16),
                          Center(
                            child: Text(
                              'No logs matching filters found.',
                              style: TextStyle(color: Colors.white.withValues(alpha: 0.5), fontSize: 16),
                            ),
                          ),
                        ],
                      )
                    : ListView.builder(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
                        itemCount: _filteredLogs.length,
                        itemBuilder: (context, index) {
                          return _buildLogCard(_filteredLogs[index]);
                        },
                      ),
          ),
        ),
      ],
    );
  }

  Widget _buildFilterTab(String type) {
    final isSelected = _filterType == type;
    Color accentColor = Colors.cyan;
    if (type == 'Success') accentColor = Colors.teal;
    if (type == 'Failed') accentColor = Colors.redAccent;

    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() {
            _filterType = type;
          });
          _applyFilter();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: isSelected ? accentColor.withValues(alpha: 0.15) : Colors.white.withValues(alpha: 0.02),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected ? accentColor.withValues(alpha: 0.5) : Colors.white.withValues(alpha: 0.05),
              width: 1,
            ),
          ),
          child: Center(
            child: Text(
              type,
              style: TextStyle(
                color: isSelected ? accentColor : Colors.grey,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                fontSize: 13,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLogCard(UssdLog log) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: log.success ? Colors.teal.withValues(alpha: 0.2) : Colors.redAccent.withValues(alpha: 0.2),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Row 1: Status Icon, Title, Date
          Row(
            children: [
              Icon(
                log.success ? Icons.check_circle_outline : Icons.error_outline,
                color: log.success ? Colors.tealAccent : Colors.redAccent,
                size: 20,
              ),
              const SizedBox(width: 8),
              Text(
                log.carrierName,
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.white),
              ),
              if (log.subscriptionId != null) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.white10,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'SIM ${log.subscriptionId}',
                    style: const TextStyle(fontSize: 9, color: Colors.white70, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
              const Spacer(),
              Text(
                _formatDateTime(log.timestamp),
                style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.5)),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Row 2: USSD Code & Trigger Type
          Row(
            children: [
              const Text('USSD Dialed: ', style: TextStyle(color: Colors.grey, fontSize: 13)),
              Text(
                log.ussdCode.isEmpty ? 'N/A' : log.ussdCode,
                style: const TextStyle(color: Colors.cyanAccent, fontWeight: FontWeight.bold, fontSize: 13),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Row 3: Response Message Detail
          const Text('Response Description:', style: TextStyle(color: Colors.grey, fontSize: 12)),
          const SizedBox(height: 4),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.black12,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white.withValues(alpha: 0.04), width: 1),
            ),
            child: Text(
              log.message,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 12,
                color: log.success ? Colors.tealAccent : Colors.redAccent.withValues(alpha: 0.8),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _formatDateTime(DateTime dt) {
    final month = dt.month.toString().padLeft(2, '0');
    final day = dt.day.toString().padLeft(2, '0');
    final hour = dt.hour.toString().padLeft(2, '0');
    final minute = dt.minute.toString().padLeft(2, '0');
    final second = dt.second.toString().padLeft(2, '0');
    return '$month-$day $hour:$minute:$second';
  }
}
