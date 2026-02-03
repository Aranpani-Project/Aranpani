import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'dart:async';
import 'package:google_fonts/google_fonts.dart';

// --- IMPORTS ---
import 'district_places_screen.dart';
import 'temple_detail_screen.dart'; 
import 'completed_temple_detail_screen.dart'; // Ensure this is imported

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({Key? key}) : super(key: key);

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int activeTab = 0; // 0: Projects, 1: Users, 2: Completed (NEW TAB)
  String searchQuery = '';
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  List<Map<String, dynamic>> districts = [];
  List<Map<String, dynamic>> users = [];
  List<Map<String, dynamic>> completedProjects = []; // List for Tab 3
  List<Map<String, dynamic>> notifications = [];
  Map<String, String> _projectNamesCache = {}; 
  bool isLoading = true;

  StreamSubscription? _projectsSubscription;
  StreamSubscription? _usersSubscription;
  StreamSubscription? _requestsSubscription; 

  @override
  void initState() {
    super.initState();
    _startRealTimeListeners();
  }

  @override
  void dispose() {
    _projectsSubscription?.cancel();
    _usersSubscription?.cancel();
    _requestsSubscription?.cancel();
    super.dispose();
  }

  void _startRealTimeListeners() {
    setState(() => isLoading = true);

    // 1. Listen to Projects (Handles Dashboard & Completed Tab)
    _projectsSubscription = FirebaseFirestore.instance
        .collection('projects')
        .snapshots()
        .listen((projectsSnap) {
      
      for (var doc in projectsSnap.docs) {
        _projectNamesCache[doc.id] = (doc.data()['place'] ?? 'Unknown Project').toString();
      }

      // 2. Listen to Users
      _usersSubscription?.cancel();
      _usersSubscription = FirebaseFirestore.instance
          .collection('users')
          .snapshots()
          .listen((usersSnap) {
        _processDashboardData(projectsSnap, usersSnap);
      });
    });

    // 3. Listen to Notifications
    _requestsSubscription = FirebaseFirestore.instance
        .collection('project_completion_requests')
        .where('status', isEqualTo: 'pending')
        .snapshots()
        .listen((requestsSnap) {
      _processNotifications(requestsSnap);
    }, onError: (e) => print("Firebase Error: $e"));
  }

  void _processNotifications(QuerySnapshot snap) {
    List<Map<String, dynamic>> newNotifications = [];
    for (var doc in snap.docs) {
      final data = doc.data() as Map<String, dynamic>;
      final projectId = (data['projectId'] ?? '').toString();
      final areaName = _projectNamesCache[projectId] ?? 'Unknown Area';
      
      newNotifications.add({
        'id': doc.id, 
        'type': 'completion_request',
        'projectId': projectId,
        'message': 'Project Completion Request : $areaName',
        'time': data['createdAt'],
        'read': false,
      });
    }
    // Sort Newest First
    newNotifications.sort((a, b) {
      Timestamp tA = a['time'] is Timestamp ? a['time'] : Timestamp.now();
      Timestamp tB = b['time'] is Timestamp ? b['time'] : Timestamp.now();
      return tB.compareTo(tA);
    });

    if (mounted) setState(() => notifications = newNotifications);
  }

  String _formatTime(dynamic timestamp) {
    if (timestamp == null) return 'Just now';
    if (timestamp is Timestamp) {
      final dt = timestamp.toDate();
      return "${dt.hour}:${dt.minute.toString().padLeft(2, '0')}";
    }
    return 'Just now';
  }

  Future<void> _handleNotificationClick(String projectId) async {
    Navigator.pop(context);
    if (projectId.isEmpty) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => const Center(child: CircularProgressIndicator(color: Color(0xFFD4AF37))),
    );

    try {
      final doc = await FirebaseFirestore.instance.collection('projects').doc(projectId).get();
      if (mounted) Navigator.pop(context);

      if (doc.exists && mounted) {
        Navigator.push(
          context, 
          MaterialPageRoute(
            builder: (_) => TempleDetailScreen(templeId: projectId, initialTempleData: doc.data()!)
          )
        );
      }
    } catch (e) {
      if (mounted) Navigator.pop(context);
    }
  }

  void _processDashboardData(QuerySnapshot projectsSnap, QuerySnapshot usersSnap) {
    try {
      final Set<String> idsWithOngoing = {};
      final Set<String> idsWithProposals = {};
      final Map<String, Map<String, dynamic>> byDistrict = {};
      final List<Map<String, dynamic>> completedList = []; // For Tab 3

      for (final doc in projectsSnap.docs) {
        final data = doc.data() as Map<String, dynamic>;
        final String dName = (data['district'] ?? '').toString().trim();
        final String uId = (data['userId'] ?? '').toString().trim();
        final String status = (data['status'] ?? 'pending').toString().toLowerCase();
        final bool isSanctioned = data['isSanctioned'] == true;

        // User Stats Logic
        if (uId.isNotEmpty) {
          idsWithProposals.add(uId);
          if (isSanctioned || status == 'ongoing') idsWithOngoing.add(uId);
        }

        // COMPLETED PROJECTS LOGIC (New Tab)
        if (status == 'completed') {
          Map<String, dynamic> projectData = Map.from(data);
          projectData['id'] = doc.id;
          projectData['projectId'] = doc.id; 
          completedList.add(projectData);
        }

        // District Logic
        if (dName.isNotEmpty && dName.toLowerCase() != 'null') {
          final entry = byDistrict.putIfAbsent(dName, () => {
            'id': dName, 'name': dName, 'places': 0, 'newRequests': 0, '_placeSet': <String>{},
          });

          final placeName = (data['place'] ?? '').toString();
          if (placeName.isNotEmpty) {
            (entry['_placeSet'] as Set<String>).add(placeName);
            entry['places'] = (entry['_placeSet'] as Set<String>).length;
          }

          if (!isSanctioned && status == 'pending') {
            entry['newRequests'] = (entry['newRequests'] as int) + 1;
          }
        }
      }

      // Process Users
      final List<Map<String, dynamic>> allUsers = usersSnap.docs.map((doc) {
        final data = doc.data() as Map<String, dynamic>;
        return {
          'id': doc.id,
          'name': data['name'] ?? data['contactName'] ?? 'Unknown',
          'phone': data['phone'] ?? data['phoneNumber'] ?? 'N/A',
          'district': data['district'] ?? 'N/A',
          'taluk': data['taluk'] ?? 'N/A',
          'isOngoing': idsWithOngoing.contains(doc.id),
          'hasProposal': idsWithProposals.contains(doc.id),
        };
      }).toList();

      allUsers.sort((a, b) => a['name'].toString().compareTo(b['name'].toString()));

      if (mounted) {
        setState(() {
          districts = byDistrict.values.toList();
          districts.sort((a, b) => (b['newRequests'] as int).compareTo(a['newRequests'] as int));
          users = allUsers;
          completedProjects = completedList; // Update completed list
          isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('Error: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: const Color(0xFFFFF7E8),
      endDrawer: _buildNotificationsDrawer(),
      body: Column(
        children: [
          _buildHeader(),
          Expanded(
            child: isLoading
                ? const Center(child: CircularProgressIndicator(color: Color(0xFF6D1B1B)))
                : Column(
                    children: [
                      _buildSearchBar(),
                      Expanded(
                        child: _buildCurrentTabList(), // Dynamic List based on Tab
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildCurrentTabList() {
    if (activeTab == 0) return _buildDistrictsList();
    if (activeTab == 1) return _buildUsersList();
    return _buildCompletedList(); // Tab 2: Completed Projects
  }

  Widget _buildHeader() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(colors: [Color(0xFF6D1B1B), Color(0xFF4A1010)]),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      IconButton(icon: const Icon(Icons.menu, color: Color(0xFFFFF4D6)), onPressed: _showAdminMenu),
                      const SizedBox(width: 8),
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Admin Dashboard', style: TextStyle(color: Color(0xFFFFF4D6), fontSize: 20, fontWeight: FontWeight.bold)),
                          Text('Real-time Monitoring', style: TextStyle(color: Color(0xFFD4AF37), fontSize: 13)),
                        ],
                      ),
                    ],
                  ),
                  _buildNotificationIcon(),
                ],
              ),
              const SizedBox(height: 16),
              // --- 3 TABS ---
              Row(
                children: [
                  Expanded(child: _buildTab('Projects', Icons.location_on, 0)),
                  const SizedBox(width: 8),
                  Expanded(child: _buildTab('Users', Icons.people, 1)),
                  const SizedBox(width: 8),
                  Expanded(child: _buildTab('Completed', Icons.verified, 2)), // Tab 2
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNotificationIcon() {
    return Stack(
      children: [
        IconButton(
          icon: const Icon(Icons.notifications, color: Color(0xFFFFF4D6)),
          onPressed: () => _scaffoldKey.currentState?.openEndDrawer(),
        ),
        if (notifications.isNotEmpty)
          Positioned(
            right: 8, top: 8,
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: const BoxDecoration(color: Color(0xFFD4AF37), shape: BoxShape.circle),
              child: Text('${notifications.length}', style: const TextStyle(color: Color(0xFF6D1B1B), fontSize: 10, fontWeight: FontWeight.bold)),
            ),
          ),
      ],
    );
  }

  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: TextField(
        onChanged: (value) => setState(() => searchQuery = value),
        decoration: InputDecoration(
          hintText: 'Search...',
          hintStyle: const TextStyle(color: Color(0xFF4A1010), fontSize: 14),
          prefixIcon: const Icon(Icons.search, color: Color(0xFF6D1B1B)),
          filled: true,
          fillColor: const Color(0xFFFFFBF2),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: Color(0xFFB8962E))),
        ),
      ),
    );
  }

  Widget _buildTab(String label, IconData icon, int index) {
    final isActive = activeTab == index;
    return GestureDetector(
      onTap: () => setState(() { activeTab = index; searchQuery = ''; }),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: isActive ? const Color(0xFFD4AF37) : const Color(0xFFB8962E).withOpacity(0.3),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column( 
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18, color: isActive ? const Color(0xFF6D1B1B) : Colors.white),
            const SizedBox(height: 4),
            Text(label, style: TextStyle(color: isActive ? const Color(0xFF6D1B1B) : Colors.white, fontWeight: FontWeight.w600, fontSize: 11)),
          ],
        ),
      ),
    );
  }

  // --- LIST BUILDERS ---

  Widget _buildDistrictsList() {
    final filtered = districts.where((d) => d['name'].toString().toLowerCase().contains(searchQuery.toLowerCase())).toList();
    if (filtered.isEmpty) return const Center(child: Text("No districts found"));
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: filtered.length,
      itemBuilder: (context, index) {
        final district = filtered[index];
        return Card(
          color: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: ListTile(
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => DistrictPlacesScreen(districtId: district['id']))),
            title: Text(district['name'], style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF4A1010))),
            subtitle: Text('${district['places']} Places'),
            trailing: (district['newRequests'] ?? 0) > 0 
              ? Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(color: const Color(0xFF6D1B1B), borderRadius: BorderRadius.circular(12)),
                  child: Text('${district['newRequests']} NEW', style: const TextStyle(color: Color(0xFFFFF4D6), fontSize: 10)),
                )
              : const Icon(Icons.chevron_right),
          ),
        );
      },
    );
  }

  Widget _buildUsersList() {
    final filtered = users.where((u) => u['name'].toString().toLowerCase().contains(searchQuery.toLowerCase())).toList();
    if (filtered.isEmpty) return const Center(child: Text("No users found"));
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: filtered.length,
      itemBuilder: (context, index) {
        final user = filtered[index];
        return Card(
          color: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: ListTile(
            title: Text(user['name'], style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(user['phone']),
            trailing: user['isOngoing'] == true 
              ? const Chip(label: Text("Active", style: TextStyle(color: Colors.white, fontSize: 10)), backgroundColor: Colors.green)
              : null,
          ),
        );
      },
    );
  }

  // --- NEW: COMPLETED PROJECTS LIST ---
  Widget _buildCompletedList() {
    final filtered = completedProjects.where((p) => p['place'].toString().toLowerCase().contains(searchQuery.toLowerCase())).toList();
    if (filtered.isEmpty) return const Center(child: Text("No completed projects found"));
    
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: filtered.length,
      itemBuilder: (context, index) {
        final project = filtered[index];
        return Card(
          color: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          margin: const EdgeInsets.only(bottom: 12),
          child: ListTile(
            leading: const CircleAvatar(backgroundColor: Colors.green, child: Icon(Icons.check, color: Colors.white)),
            title: Text(project['place'] ?? 'Unknown', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF4A1010))),
            subtitle: Text("Budget: ₹${project['estimatedAmount'] ?? 0}"),
            trailing: const Icon(Icons.arrow_forward_ios, size: 16),
            onTap: () {
              // Open the Full Report using existing Completed Screen
              Navigator.push(
                context, 
                MaterialPageRoute(
                  builder: (_) => CompletedTempleDetailScreen(
                    temple: project, 
                    onUpdated: (val) {}, // No updates needed for completed
                  )
                )
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildNotificationsDrawer() {
    return Drawer(
      backgroundColor: const Color(0xFFFFF7E8),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: const BoxDecoration(color: Color(0xFF6D1B1B)),
            child: SafeArea(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Notifications', style: TextStyle(color: Color(0xFFFFF4D6), fontSize: 18, fontWeight: FontWeight.bold)),
                  IconButton(icon: const Icon(Icons.close, color: Colors.white), onPressed: () => Navigator.pop(context)),
                ],
              ),
            ),
          ),
          Expanded(
            child: notifications.isEmpty 
              ? const Center(child: Text("No new updates"))
              : ListView.builder(
                  itemCount: notifications.length, 
                  itemBuilder: (context, index) {
                    final notif = notifications[index];
                    return ListTile(
                      title: Text(notif['message'], style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
                      subtitle: Text(_formatTime(notif['time'])),
                      onTap: () => _handleNotificationClick(notif['projectId']),
                    );
                  }
                ),
          ),
        ],
      ),
    );
  }

  void _showAdminMenu() {
    showModalBottomSheet(
      context: context,
      builder: (context) => SafeArea(
        child: ListTile(
          leading: const Icon(Icons.logout, color: Colors.red), 
          title: const Text('Logout'), 
          onTap: () => Navigator.pop(context),
        ),
      ),
    );
  }
}