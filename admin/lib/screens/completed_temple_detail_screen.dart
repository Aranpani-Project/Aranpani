import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

class CompletedTempleDetailScreen extends StatefulWidget {
  final Map<String, dynamic> temple;
  final void Function(Map<String, dynamic>?) onUpdated;

  const CompletedTempleDetailScreen({
    Key? key,
    required this.temple,
    required this.onUpdated,
  }) : super(key: key);

  @override
  State<CompletedTempleDetailScreen> createState() =>
      _CompletedTempleDetailScreenState();
}

class _CompletedTempleDetailScreenState
    extends State<CompletedTempleDetailScreen> {
  static const Color primaryMaroon = Color(0xFF6D1B1B);
  static const Color primaryGold = Color(0xFFD4AF37);
  static const Color backgroundCream = Color(0xFFFFF7E8);
  static const Color darkMaroonText = Color(0xFF4A1010);

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  late Map<String, dynamic> temple;
  late String projectId;

  // New Variables for User Data Fetching
  Map<String, dynamic>? _userProfile;
  bool _loadingUser = true;

  List<Map<String, dynamic>> works = [];
  List<Map<String, dynamic>> transactions = [];
  List<Map<String, dynamic>> bills = [];

  bool loadingWorks = true;
  bool loadingTransactions = true;
  bool loadingBills = true;

  String _s(dynamic v) => v?.toString() ?? '';

  num _n(dynamic v) {
    if (v is num) return v;
    if (v is String) return num.tryParse(v) ?? 0;
    return 0;
  }

  DateTime? _toDate(dynamic v) {
    if (v == null) return null;
    if (v is DateTime) return v;
    if (v is Timestamp) return v.toDate();
    return DateTime.tryParse(v.toString());
  }

  String _fmtDate(dynamic v) {
    final d = _toDate(v);
    if (d == null) return '';
    return '${d.day.toString().padLeft(2, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.year}';
  }

  @override
  void initState() {
    super.initState();
    temple = Map<String, dynamic>.from(widget.temple);
    projectId = (temple['projectId'] ?? '').toString();

    _fetchUserProfile(); // Fetch user data immediately
    _loadWorks();
    _loadTransactions();
    _loadBills();
  }

  // --- NEW: Fetch User Profile to fill blanks ---
  Future<void> _fetchUserProfile() async {
    try {
      final uid = temple['userId'];
      if (uid != null) {
        final doc = await _firestore.collection('users').doc(uid).get();
        if (doc.exists) {
          if (mounted) {
            setState(() {
              _userProfile = doc.data();
              _loadingUser = false;
            });
          }
          return;
        }
      }
    } catch (e) {
      debugPrint("Error fetching user profile: $e");
    }
    if (mounted) setState(() => _loadingUser = false);
  }

  Future<void> _loadWorks() async {
    if (projectId.isEmpty) {
      setState(() { loadingWorks = false; works = []; });
      return;
    }
    setState(() => loadingWorks = true);
    try {
      final snap = await _firestore
          .collection('project_tasks')
          .where('projectId', isEqualTo: projectId)
          .where('status', isEqualTo: 'completed')
          .orderBy('completedAt', descending: true)
          .get();

      works = snap.docs.map<Map<String, dynamic>>((d) {
        final data = d.data();
        return {
          'id': d.id,
          'name': data['taskName'] ?? '',
          'description': data['description'] ?? '',
          'date': data['completedAt'] ?? data['createdAt'],
          'imageUrls': (data['endImages'] as List? ?? []).map((e) => e.toString()).toList(),
        };
      }).toList();
    } catch (e) {
      works = [];
    } finally {
      if (mounted) setState(() => loadingWorks = false);
    }
  }

  Future<void> _loadTransactions() async {
    if (projectId.isEmpty) {
      setState(() { loadingTransactions = false; transactions = []; });
      return;
    }
    setState(() => loadingTransactions = true);
    try {
      final snap = await _firestore
          .collection('transactions')
          .where('projectId', isEqualTo: projectId)
          .get();

      transactions = snap.docs.map<Map<String, dynamic>>((d) {
        final data = d.data();
        return {
          'id': d.id,
          'amount': _n(data['amount']),
          'description': data['title'] ?? '',
          'date': data['date'],
          'transactionId': data['transactionId'] ?? '',
          'status': data['status']
        };
      }).toList();
    } catch (e) {
      transactions = [];
    } finally {
      if (mounted) setState(() => loadingTransactions = false);
    }
  }

  Future<void> _loadBills() async {
    if (projectId.isEmpty) {
      setState(() { loadingBills = false; bills = []; });
      return;
    }
    setState(() => loadingBills = true);
    try {
      final snap = await _firestore
          .collection('bills')
          .where('projectId', isEqualTo: projectId)
          .get();

      bills = snap.docs.map<Map<String, dynamic>>((d) {
        final data = d.data();
        return {
          'id': d.id,
          'title': data['title'] ?? '',
          'amount': _n(data['amount']),
          'createdAt': data['createdAt'],
          'imageUrls': (data['imageUrls'] as List? ?? []).map((e) => e.toString()).toList(),
        };
      }).toList();
    } catch (e) {
      bills = [];
    } finally {
      if (mounted) setState(() => loadingBills = false);
    }
  }

  void _showFullImage(String url) {
    showDialog(
      context: context,
      barrierColor: Colors.black.withOpacity(0.85),
      builder: (_) => GestureDetector(
        onTap: () => Navigator.pop(context),
        child: Center(
          child: InteractiveViewer(
            minScale: 0.8,
            maxScale: 4,
            child: Image.network(url),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // --- COMBINE DATA: Project Data + Fetched User Profile ---
    final String userName = _s(temple['contactName']).isNotEmpty ? _s(temple['contactName']) 
                          : (_userProfile?['name'] ?? _userProfile?['username'] ?? _s(temple['userName']));
                          
    final String userPhone = _s(temple['contactPhone']).isNotEmpty ? _s(temple['contactPhone']) 
                           : (_userProfile?['phone'] ?? _userProfile?['phoneNumber'] ?? _s(temple['userPhone']));
                           
    final String userEmail = _userProfile?['email'] ?? _s(temple['userEmail']);

    final String status = _s(temple['status']).isEmpty ? 'completed' : _s(temple['status']);
    final String completedDate = temple['completedDate'] == null ? 'N/A' : _fmtDate(temple['completedDate']);
    final List<String> siteImages = (temple['imageUrls'] as List? ?? []).map((e) => e.toString()).toList();

    // Financial Calc
    num totalDonated = 0;
    for (var t in transactions) {
      if (t['status'] == 'paid') totalDonated += (t['amount'] as num);
    }
    num totalBillsAmount = 0;
    for (var b in bills) {
      totalBillsAmount += (b['amount'] as num);
    }

    return WillPopScope(
      onWillPop: () async {
        widget.onUpdated(temple);
        Navigator.pop(context);
        return false;
      },
      child: Scaffold(
        backgroundColor: backgroundCream,
        body: Column(
          children: [
            _buildHeader(status),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    child: ListTile(
                      title: const Text('Project Completed'),
                      subtitle: Text('Completed on: $completedDate'),
                      leading: const CircleAvatar(backgroundColor: Colors.green, child: Icon(Icons.check, color: Colors.white)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  
                  // --- INFO CARD WITH FILLED USER DATA ---
                  _buildInfoCard(userName, userPhone, userEmail),
                  
                  const SizedBox(height: 12),
                  if (siteImages.isNotEmpty) _buildSiteImagesCard(siteImages),
                  const SizedBox(height: 12),
                  
                  // --- FINANCIAL SUMMARY ---
                  _buildFinanceSummaryCard(totalDonated, totalBillsAmount),
                  
                  const SizedBox(height: 12),
                  _buildWorksCard(),
                  const SizedBox(height: 12),
                  _buildTransactionsCard(),
                  const SizedBox(height: 12),
                  _buildBillsCard(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(String status) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(colors: [primaryMaroon, primaryGold]),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back, color: Colors.white),
                onPressed: () => widget.onUpdated(temple),
              ),
              Text(
                _s(temple['place']).isEmpty ? 'Temple Project' : _s(temple['place']),
                style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
              ),
              Text(
                'Status: ${status.toUpperCase()}',
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInfoCard(String name, String phone, String email) {
    return Card(
      color: const Color(0xFFFFF2D5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('User & Project Info', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: darkMaroonText)),
            const SizedBox(height: 8),
            _infoRow('User', name),
            _infoRow('Phone', phone),
            _infoRow('Email', email),
            const Divider(),
            _infoRow('Place', _s(temple['place'])),
            _infoRow('District', _s(temple['district'])),
            _infoRow('Taluk', _s(temple['taluk'])),
            _infoRow('Estimated', '₹${_n(temple['estimatedAmount'])}'),
          ],
        ),
      ),
    );
  }

  Widget _buildSiteImagesCard(List<String> urls) {
    return Card(
      color: const Color(0xFFFFF7E8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Site Photos', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: darkMaroonText)),
            const SizedBox(height: 8),
            SizedBox(
              height: 110,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: urls.map((url) => Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: GestureDetector(
                    onTap: () => _showFullImage(url),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.network(url, width: 140, height: 110, fit: BoxFit.cover),
                    ),
                  ),
                )).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFinanceSummaryCard(num totalDonated, num totalBills) {
    return Card(
      color: const Color(0xFFFFF2D5),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Financial Summary', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: darkMaroonText)),
            const SizedBox(height: 6),
            Text('Total donations received: ₹$totalDonated'),
            Text('Total bills: ₹$totalBills'),
            const Divider(),
            Text('Net remaining: ₹${totalDonated - totalBills}', style: const TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }

  Widget _buildWorksCard() {
    if (loadingWorks) return const Center(child: CircularProgressIndicator());
    return Card(
      color: const Color(0xFFFFF7E8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Works Done', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: darkMaroonText)),
            const SizedBox(height: 8),
            if (works.isEmpty) const Text('No works recorded.', style: TextStyle(color: Colors.grey)),
            ...works.map((w) => ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(_s(w['name']), style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(_fmtDate(w['date'])),
              trailing: const Icon(Icons.check_circle, color: Colors.green),
            )).toList(),
          ],
        ),
      ),
    );
  }

  Widget _buildTransactionsCard() {
    if (loadingTransactions) return const Center(child: CircularProgressIndicator());
    return Card(
      color: const Color(0xFFFFF2D5),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Transactions', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: darkMaroonText)),
            const SizedBox(height: 8),
            if (transactions.isEmpty) const Text('No transactions.', style: TextStyle(color: Colors.grey)),
            ...transactions.map((t) => ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('₹${_n(t['amount'])}', style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(_s(t['description'])),
              trailing: Text(_fmtDate(t['date'])),
            )).toList(),
          ],
        ),
      ),
    );
  }

  Widget _buildBillsCard() {
    if (loadingBills) return const Center(child: CircularProgressIndicator());
    return Card(
      color: const Color(0xFFFFF7E8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Bills', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: darkMaroonText)),
            const SizedBox(height: 8),
            if (bills.isEmpty) const Text('No bills.', style: TextStyle(color: Colors.grey)),
            ...bills.map((b) => ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(_s(b['title']), style: const TextStyle(fontWeight: FontWeight.bold)),
              trailing: Text('₹${_n(b['amount'])}'),
            )).toList(),
          ],
        ),
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(width: 100, child: Text(label, style: const TextStyle(fontWeight: FontWeight.w500, color: Colors.brown))),
          Expanded(child: Text(value.isEmpty ? '-' : value, style: const TextStyle(fontWeight: FontWeight.bold, color: darkMaroonText))),
        ],
      ),
    );
  }
}